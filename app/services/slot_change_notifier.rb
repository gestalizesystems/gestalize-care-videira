# Avisa cliente e admin de uma troca de turno.
#
# O cliente paga a diferença no site no ato da troca, então o e-mail espera a
# confirmação do pagamento. Na troca feita pelo admin o cliente não está no
# site: o aviso sai na hora, e outro quando a diferença for paga.
class SlotChangeNotifier < ApplicationService
  def initialize(details:, charge: nil)
    @details = details.symbolize_keys
    @charge  = charge
  end

  def call
    booking = Booking.find_by(id: @details[:booking_id])
    old_av  = Availability.find_by(id: @details[:old_availability_id])
    new_av  = Availability.find_by(id: @details[:new_availability_id])
    return failure("Troca de turno incompleta.") unless booking && old_av && new_av

    changes = {
      old_availability:       old_av,
      new_availability:       new_av,
      old_price_cents:        @details[:old_price_cents],
      new_price_cents:        @details[:new_price_cents],
      credit_used_cents:      @details[:credit_used_cents],
      credit_generated_cents: @details[:credit_generated_cents],
      charge:                 @charge
    }
    BookingMailer.slot_change(booking, **changes).deliver_later
    BookingMailer.admin_slot_change_notification(booking, **changes).deliver_later
    success(booking)
  end
end
