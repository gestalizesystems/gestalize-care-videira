# Troca o turno de uma reserva confirmada.
#
# Cliente: turno mais barato gera crédito; mais caro usa o crédito disponível e
# cobra o restante. Havendo cobrança, o novo turno fica retido e a troca só
# acontece quando o pagamento é confirmado (DifferencePaymentConfirmer).
#
# Admin: nunca há cobrança. Turno mais barato gera crédito; no mais caro a
# reserva mantém o preço pago, para não virar crédito em trocas futuras.
class AdminBookingSlotChanger < ApplicationService
  class ChangeError < StandardError; end

  def initialize(booking:, new_availability:, by_admin: false)
    @booking  = booking
    @new_av   = new_availability
    @by_admin = by_admin
  end

  def call
    return failure("Selecione um turno.")   unless @booking && @new_av
    return failure("Turno indisponível.")   unless @new_av.available?
    return failure("Este turno já passou.") if     @new_av.past?

    @old_av = @booking.availability
    return failure("Selecione um turno diferente do atual.") if @old_av&.id == @new_av.id

    @group = @booking.booking_group
    return failure("Só reservas confirmadas podem ser alteradas.") unless @group.confirmed?

    # Uma troca anterior não paga deixa de valer: libera o turno e o crédito retidos.
    @group.release_pending_slot_changes!(booking: @booking)

    diff = @new_av.price_cents - @booking.price_cents # > 0 mais caro, < 0 mais barato

    if diff.positive? && !@by_admin
      balance   = Credit.balance_for(user: @group.dentist, clinic: @group.clinic)
      credit    = [ diff, balance ].min
      remaining = diff - credit
      return hold_until_paid(credit, remaining) if remaining.positive?

      change_now(credit_used: credit)
    else
      change_now(credit_generated: [ -diff, 0 ].max, keep_price: diff.positive?)
    end
  rescue ChangeError => e
    failure(e.message)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    log_error(e.message)
    failure("Erro ao alterar turno.")
  end

  private

  def change_now(credit_used: 0, credit_generated: 0, keep_price: false)
    details = slot_change_details(credit_used: credit_used, credit_generated: credit_generated)
    # Troca do admin para turno mais caro: o aviso não menciona valores.
    details.merge!(old_price_cents: nil, new_price_cents: nil) if keep_price

    ActiveRecord::Base.transaction do
      lock_new_availability!
      consume_credit(credit_used) if credit_used.positive?
      if credit_generated.positive?
        Credit.create!(
          user:                 @group.dentist,
          clinic:               @group.clinic,
          source_booking_group: @group,
          amount_cents:         credit_generated,
          reason:               "Diferença de alteração de reserva"
        )
      end
      @booking.move_to!(@new_av, price_cents: keep_price ? @booking.price_cents : @new_av.price_cents)
    end

    GoogleCalendarSyncJob.perform_later("update_slot", @booking.id)
    SlotChangeNotifier.call(details: details)
    success({ group: @group, charge: nil })
  end

  def hold_until_paid(credit_used, remaining)
    nsu      = SecureRandom.uuid
    checkout = InfinitePay::DifferenceCheckoutCreator.call(
      booking_group: @group, amount_cents: remaining, order_nsu: nsu
    )
    return failure(checkout.error) unless checkout.success?

    details = slot_change_details(credit_used: credit_used)
    charge  = ActiveRecord::Base.transaction do
      lock_new_availability!
      @new_av.update!(status: "booked")
      credit_ids = credit_used.positive? ? consume_credit(credit_used) : []

      @group.payments.create!(
        id:           nsu,
        clinic:       @group.clinic,
        gateway:      "infinitepay",
        status:       "pending",
        amount_cents: remaining,
        checkout_url: checkout.value[:checkout_url],
        expires_at:   checkout.value[:expires_at],
        slot_change:  details.merge(credit_ids: credit_ids)
      )
    end

    success({ group: @group, charge: charge })
  end

  def slot_change_details(credit_used: 0, credit_generated: 0)
    {
      booking_id:             @booking.id,
      old_availability_id:    @old_av&.id,
      new_availability_id:    @new_av.id,
      old_price_cents:        @booking.price_cents,
      new_price_cents:        @new_av.price_cents,
      credit_used_cents:      credit_used,
      credit_generated_cents: credit_generated
    }
  end

  def lock_new_availability!
    @new_av.lock!
    raise ChangeError, "Turno indisponível." unless @new_av.available?
  end

  # Consome exatamente `amount` e devolve os ids dos créditos usados. O crédito
  # maior que o necessário é dividido, para que a troca possa ser desfeita.
  def consume_credit(amount)
    remaining = amount
    used_ids  = []
    Credit.available
      .where(user: @group.dentist, clinic: @group.clinic)
      .lock("FOR UPDATE")
      .order(:created_at)
      .each do |credit|
        break if remaining <= 0
        change = credit.amount_cents - remaining
        if change.positive?
          Credit.create!(
            user:         credit.user,
            clinic:       credit.clinic,
            amount_cents: change,
            in_revenue:   credit.in_revenue,
            reason:       "Troco de crédito"
          )
          credit.amount_cents = remaining
        end
        credit.update!(used_at: Time.current, used_on_booking_group: @group)
        used_ids << credit.id
        remaining -= credit.amount_cents
      end
    raise ChangeError, "Seu saldo de créditos mudou. Tente novamente." if remaining.positive?

    used_ids
  end
end
