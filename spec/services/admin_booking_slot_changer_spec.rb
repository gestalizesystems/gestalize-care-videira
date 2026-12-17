require "rails_helper"

RSpec.describe AdminBookingSlotChanger, type: :service do
  include ActiveJob::TestHelper

  let(:clinic)  { create(:clinic) }
  let!(:owner)  { create(:user, :owner, clinic: clinic) }
  let(:dentist) { create(:user, :dentist, clinic: clinic) }
  let(:group) do
    create(:booking_group, :confirmed, clinic: clinic, dentist: dentist, subtotal_cents: 15_000, total_cents: 15_000)
  end
  let(:old_av)  { create(:availability, :booked, clinic: clinic, price_cents: 15_000) }
  let(:booking) { create(:booking, :confirmed, clinic: clinic, booking_group: group, availability: old_av, dentist: dentist) }

  before do
    booking
    allow(GoogleCalendarSyncJob).to receive(:perform_later)
    allow(InfinitePay::DifferenceCheckoutCreator).to receive(:call).and_return(
      ApplicationService::Result.new(
        success: true,
        value:   { checkout_url: "https://checkout.infinitepay.io/dif", expires_at: 30.minutes.from_now }
      )
    )
    ActionMailer::Base.deliveries.clear
  end

  def change_to(price_cents, date: Date.current + 5.days, **options)
    new_av = create(:availability, clinic: clinic, price_cents: price_cents, date: date)
    perform_enqueued_jobs do
      expect(described_class.call(booking: booking, new_availability: new_av, **options).success?).to be true
    end
    new_av
  end

  def charge = group.payments.reload.max_by(&:created_at)

  def pay_difference(payment = charge)
    perform_enqueued_jobs { DifferencePaymentConfirmer.call(payment: payment) }
  end

  def balance = Credit.balance_for(user: dentist, clinic: clinic)

  def expect_original_slot_kept(new_av)
    expect(booking.reload).to have_attributes(availability_id: old_av.id, price_cents: 15_000)
    expect(old_av.reload).to be_booked
    expect(new_av.reload).to be_available
    expect(group.reload).to be_confirmed
    expect(group.total_cents).to eq(15_000)
  end

  # Confere que saiu um e-mail para cada um e devolve os corpos em texto.
  def sent_texts
    mails = ActionMailer::Base.deliveries
    expect(mails.map { |m| [ m.to.first, m.subject ] }).to contain_exactly(
      [ dentist.email, "Reserva alterada — Videira Clinic" ],
      [ owner.email, "Reserva alterada — #{dentist.name}" ]
    )
    mails.each { |m| expect(m.html_part.decoded).to include("Reserva alterada") }
    mails.map { |m| m.text_part.decoded }
  end

  it "avisa cliente e admin quando não há diferença de valor" do
    change_to(15_000)
    expect(sent_texts).to all(include("Sem diferença de valor."))
  end

  it "informa o crédito gerado na troca por turno mais barato" do
    change_to(10_000)
    expect(sent_texts).to all(include("Crédito gerado: R$ 50,00", "Saldo total de créditos: R$ 50,00"))
  end

  it "avisa na hora quando os créditos cobrem toda a diferença" do
    create(:credit, user: dentist, clinic: clinic, amount_cents: 8_000)
    change_to(20_000)
    expect(sent_texts).to all(include("Diferença paga com créditos: R$ 50,00", "Saldo total de créditos: R$ 30,00"))
  end

  context "quando o cliente precisa pagar a diferença" do
    before { create(:credit, user: dentist, clinic: clinic, amount_cents: 2_000) }

    it "só troca o turno e avisa depois do pagamento confirmado" do
      new_av = change_to(20_000)

      expect(booking.reload.availability_id).to eq(old_av.id)
      expect(old_av.reload).to be_booked
      expect(new_av.reload).to be_booked # retido enquanto o cliente paga
      expect(group.reload.total_cents).to eq(15_000)
      expect(ActionMailer::Base.deliveries).to be_empty

      pay_difference

      expect(booking.reload).to have_attributes(availability_id: new_av.id, price_cents: 20_000)
      expect(old_av.reload).to be_available
      expect(group.reload.total_cents).to eq(20_000)
      expect(balance).to eq(0)
      expect(sent_texts).to all(include("Diferença paga com créditos: R$ 20,00", "Diferença paga: R$ 30,00"))
    end

    it "mantém o turno original e devolve o crédito se o pagamento expirar" do
      new_av = change_to(20_000)
      charge.update!(expires_at: 1.minute.ago)
      ExpirePaymentsJob.perform_now

      expect_original_slot_kept(new_av)
      expect(balance).to eq(2_000)
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "separa só o crédito necessário e devolve o valor exato" do
      Credit.find_by(user: dentist).update!(amount_cents: 8_000)
      change_to(24_000) # diferença de 9.000: 8.000 em crédito + 1.000 a pagar
      expect(balance).to eq(0)

      group.release_pending_slot_changes!
      expect(balance).to eq(8_000)
    end

    it "converte em crédito a diferença paga depois do prazo" do
      new_av = change_to(20_000)
      payment = charge
      payment.release_slot_change!(status: "expired")
      pay_difference(payment)

      expect_original_slot_kept(new_av)
      expect(balance).to eq(5_000)
      expect(ActionMailer::Base.deliveries.map(&:subject)).to eq([ "Crédito disponível — Videira Clinic" ])
    end

    it "não processa o mesmo pagamento duas vezes" do
      change_to(20_000)
      payment = charge
      2.times { pay_difference(Payment.find(payment.id)) }
      expect(sent_texts.size).to eq(2)
    end

    it "uma nova troca desfaz a anterior não paga" do
      first_av = change_to(20_000)
      second_av = change_to(15_000, date: Date.current + 6.days)

      expect(first_av.reload).to be_available
      expect(booking.reload.availability_id).to eq(second_av.id)
      expect(balance).to eq(2_000)
    end

    it "cancelar a reserva libera o turno retido e devolve só o que foi pago" do
      create(:payment, :paid, clinic: clinic, booking_group: group, amount_cents: 15_000)
      old_av.update!(date: Date.current + 10.days)
      new_av = change_to(20_000)

      expect(BookingCanceller.call(booking: booking.reload).success?).to be true
      expect(new_av.reload).to be_available
      expect(balance).to eq(17_000)
    end
  end

  context "quando o admin faz a troca" do
    it "não cobra nem menciona valores se o novo turno for mais caro" do
      create(:credit, user: dentist, clinic: clinic, amount_cents: 2_000)
      new_av = change_to(20_000, by_admin: true)

      expect(booking.reload).to have_attributes(availability_id: new_av.id, price_cents: 15_000)
      expect(group.payments).to be_empty
      expect(balance).to eq(2_000)
      sent_texts.each { |text| expect(text).not_to match(/R\$|[Dd]iferença|[Cc]rédito/) }
    end

    it "avisa do crédito gerado se o novo turno for mais barato" do
      change_to(10_000, by_admin: true)
      expect(balance).to eq(5_000)
      expect(sent_texts).to all(include("Crédito gerado: R$ 50,00"))
    end
  end

  it "não altera reserva ainda não paga" do
    group.update!(status: "pending")
    new_av = create(:availability, clinic: clinic, price_cents: 10_000, date: Date.current + 5.days)

    expect(described_class.call(booking: booking, new_availability: new_av).success?).to be false
    expect(balance).to eq(0)
  end
end
