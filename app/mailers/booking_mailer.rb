class BookingMailer < ApplicationMailer
  GUIA_CONSULTORIO_PATH = Rails.root.join("lib/assets/Videira_Clinic_Guia_do_Consultorio.pdf")

  def confirmation(booking_group)
    @group   = booking_group
    @dentist = booking_group.dentist
    # Reserva criada pelo admin pode ainda não ter sido paga de fato.
    @amount_label = booking_group.payment.gateway == "admin" ? "Valor" : "Total pago"
    # Repositório público: a senha vem do ambiente, nunca do código.
    @door_code = ENV["CLINIC_DOOR_CODE"].presence
    attachments[GUIA_CONSULTORIO_PATH.basename.to_s] = {
      mime_type: "application/pdf",
      content:   File.binread(GUIA_CONSULTORIO_PATH)
    }
    mail(to: @dentist.email, subject: "Reserva confirmada — Videira Clinic")
  end

  # credit: crédito gerado pelo cancelamento (nil quando nada foi pago).
  def cancellation(booking_group, credit = nil)
    set_cancellation_details(booking_group, credit)
    mail(to: @dentist.email, subject: "Reserva cancelada — Videira Clinic")
  end

  def credit_issued(user, credit)
    @user   = user
    @credit = credit
    @balance_cents = Credit.balance_for(user: user, clinic: credit.clinic)
    mail(to: user.email, subject: "Crédito disponível — Videira Clinic")
  end

  def credit_removed(user, clinic, amount_cents)
    @user          = user
    @amount_cents  = amount_cents
    @balance_cents = Credit.balance_for(user: user, clinic: clinic)
    mail(to: user.email, subject: "Crédito removido — Videira Clinic")
  end

  def admin_notification(booking_group)
    @group   = booking_group
    @dentist = booking_group.dentist
    owner    = booking_group.clinic.users.find_by(role: "owner")
    return if owner.nil?

    mail(to: owner.email, subject: "Nova reserva confirmada — #{@dentist.name}")
  end

  def admin_cancellation_notification(booking_group, credit = nil)
    set_cancellation_details(booking_group, credit)
    owner = booking_group.clinic.users.find_by(role: "owner")
    return if owner.nil?

    mail(to: owner.email, subject: "Reserva cancelada — #{@dentist.name}")
  end

  # changes: ver set_slot_change_details.
  def slot_change(booking, **changes)
    set_slot_change_details(booking, **changes)
    mail(to: @dentist.email, subject: "Reserva alterada — Videira Clinic")
  end

  def admin_slot_change_notification(booking, **changes)
    set_slot_change_details(booking, **changes)
    owner = booking.clinic.users.find_by(role: "owner")
    return if owner.nil?

    mail(to: owner.email, subject: "Reserva alterada — #{@dentist.name}")
  end

  def admin_extras_notification(payment)
    @payment = payment
    @group   = payment.booking_group
    @dentist = @group.dentist
    owner    = @group.clinic.users.find_by(role: "owner")
    return if owner.nil?

    mail(to: owner.email, subject: "Insumos comprados — #{@dentist.name}")
  end

  private

  # charge: pagamento da diferença (nil se não houve). Preços nil omitem os valores.
  def set_slot_change_details(booking, old_availability:, new_availability:, old_price_cents:, new_price_cents:,
                              credit_used_cents: 0, credit_generated_cents: 0, charge: nil)
    @old_av                 = old_availability
    @new_av                 = new_availability
    @old_price_cents        = old_price_cents
    @new_price_cents        = new_price_cents
    @credit_used_cents      = credit_used_cents
    @credit_generated_cents = credit_generated_cents
    @charge                 = charge
    @dentist                = booking.booking_group.dentist
    @balance_cents          = Credit.balance_for(user: @dentist, clinic: booking.clinic)
  end

  def set_cancellation_details(booking_group, credit)
    @group         = booking_group
    @dentist       = booking_group.dentist
    @credit        = credit
    @balance_cents = Credit.balance_for(user: @dentist, clinic: booking_group.clinic)
  end
end
