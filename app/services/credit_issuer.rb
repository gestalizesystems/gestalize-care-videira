class CreditIssuer < ApplicationService
  def initialize(booking_group:, reason: nil)
    @group  = booking_group
    @reason = reason
  end

  def call
    return failure("Grupo de reserva inválido.") unless @group
    paid_total = @group.payments.paid.sum(:amount_cents)
    return success(nil) unless paid_total.positive?

    amount = refund_cents(paid_total)
    return success(nil) unless amount.positive?

    credit = Credit.create!(
      user:                 @group.dentist,
      clinic:               @group.clinic,
      source_booking_group: @group,
      amount_cents:         amount,
      reason:               @reason || "Cancelamento reserva ##{@group.id.split('-').first}"
    )

    success(credit)
  rescue ActiveRecord::RecordInvalid => e
    failure(e.message)
  end

  private

  # Devolve o que foi pago por fora (Pix/cartão/admin) mais o crédito usado na
  # reserva, limitado ao valor atual dela: o crédito vinculado inclui o troco já
  # devolvido, e trocas para turno mais barato já geraram crédito da diferença.
  def refund_cents(paid_total)
    # Na expiração, BookingGroup#expire! já devolveu o crédito aplicado.
    return paid_total if @group.expired?

    used_credit = Credit.where(used_on_booking_group: @group).sum(:amount_cents)
    [ paid_total + used_credit, @group.total_cents - unpaid_difference_cents ].min.clamp(0..)
  end

  # Cobranças antigas de troca de turno (sem slot_change) já estão no total mesmo
  # sem pagamento. Trocas retidas e insumos avulsos só entram depois de pagos.
  def unpaid_difference_cents
    @group.payments.where.not(status: "paid").reject { |p| p.extras.present? || p.slot_change? }.sum(&:amount_cents)
  end
end
