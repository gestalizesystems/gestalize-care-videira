class DifferencePaymentConfirmer < ApplicationService
  def initialize(payment:)
    @payment = payment
  end

  def call
    return success(:not_found)         unless @payment
    return success(:already_processed) if @payment.paid?

    late_credit = nil
    processed   = false

    # Lock: webhook e retorno do checkout podem chegar juntos.
    @payment.with_lock do
      next if @payment.paid?

      held = @payment.pending?
      @payment.update!(status: "paid", paid_at: Time.current)
      attach_extras_to_group! if @payment.extras.present?
      if @payment.slot_change?
        held ? apply_slot_change! : late_credit = credit_late_payment!
      end
      processed = true
    end
    return success(:already_processed) unless processed

    BookingMailer.admin_extras_notification(@payment).deliver_later if @payment.extras.present?
    if late_credit
      BookingMailer.credit_issued(late_credit.user, late_credit).deliver_later
    elsif @payment.slot_change?
      GoogleCalendarSyncJob.perform_later("update_slot", @payment.slot_change["booking_id"])
      SlotChangeNotifier.call(details: @payment.slot_change, charge: @payment)
    end
    success(@payment)
  rescue ActiveRecord::RecordInvalid => e
    log_error("payment=#{@payment&.id} error=#{e.message}")
    failure(e.message)
  end

  def apply_slot_change!
    change = @payment.slot_change
    Booking.find(change["booking_id"]).move_to!(
      Availability.find(change["new_availability_id"]), price_cents: change["new_price_cents"]
    )
  end

  # A troca já tinha sido desfeita (prazo ou desistência): o valor vira crédito.
  def credit_late_payment!
    @payment.update!(slot_change: @payment.slot_change.merge("converted_to_credit" => true))
    group = @payment.booking_group
    Credit.create!(
      user:                 group.dentist,
      clinic:               group.clinic,
      source_booking_group: group,
      amount_cents:         @payment.amount_cents,
      reason:               "Diferença paga após o prazo da alteração — convertida em crédito"
    )
  end

  # Anexa os insumos pagos à reserva e atualiza os totais do grupo.
  def attach_extras_to_group!
    group = @payment.booking_group
    added = Array(@payment.extras).sum { |e| e["price_cents"].to_i * e["quantity"].to_i }
    group.update!(
      extras:         Array(group.extras) + Array(@payment.extras),
      subtotal_cents: group.subtotal_cents.to_i + added,
      total_cents:    group.total_cents.to_i + added
    )
  end

  # Confirma a partir do payload do webhook/retorno (order_nsu = payment.id).
  def self.call_from_webhook(payload)
    payment = Payment.find_by(id: payload["order_nsu"])
    return unless payment

    result = call(payment: payment)

    if result.success?
      updates = {}
      updates[:capture_method] = payload["capture_method"] if Payment::CAPTURE_METHODS.include?(payload["capture_method"])
      updates[:gateway_id]     = payload["transaction_nsu"] if payload["transaction_nsu"].present?
      payment.update_columns(**updates) if updates.present?
    end

    result
  end
end
