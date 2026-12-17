class BookingMailer < ApplicationMailer
  GUIA_CONSULTORIO_PATH = Rails.root.join("lib/assets/Videira_Clinic_Guia_do_Consultorio.pdf")

  def confirmation(booking_group)
    @group   = booking_group
    @dentist = booking_group.dentist
    # Reserva criada pelo admin pode ainda não ter sido paga de fato.
    by_admin      = booking_group.payment.gateway == "admin"
    @title        = by_admin ? "Reserva confirmada" : "Pagamento confirmado"
    @amount_label = by_admin ? "Valor" : "Total pago"
    # Repositório público: a senha vem do ambiente, nunca do código.
    @door_code = ENV["CLINIC_DOOR_CODE"].presence
    attachments[GUIA_CONSULTORIO_PATH.basename.to_s] = {
      mime_type: "application/pdf",
      content:   File.binread(GUIA_CONSULTORIO_PATH)
    }
    mail(to: @dentist.email, subject: "#{@title} — Videira Clinic")
  end

  # credit: crédito gerado pelo cancelamento (nil quando nada foi pago).
  def cancellation(booking_group, credit = nil)
    set_cancellation_details(booking_group, credit)
    mail(to: @dentist.email, subject: "Reserva cancelada — Videira Clinic")
  end

  def credit_issued(user, credit)
    @user   = user
    @credit = credit
    mail(to: user.email, subject: "Crédito disponível — Videira Clinic")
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

  def admin_slot_change_notification(booking, old_availability)
    @booking = booking
    @old_av  = old_availability
    @new_av  = booking.availability
    @group   = booking.booking_group
    @dentist = @group.dentist
    owner    = @group.clinic.users.find_by(role: "owner")
    return if owner.nil?

    mail(to: owner.email, subject: "Turno alterado — #{@dentist.name}")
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

  def set_cancellation_details(booking_group, credit)
    @group         = booking_group
    @dentist       = booking_group.dentist
    @credit        = credit
    @balance_cents = Credit.balance_for(user: @dentist, clinic: booking_group.clinic)
  end
end
