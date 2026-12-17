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

  def change_to(price_cents, **options)
    new_av = create(:availability, clinic: clinic, price_cents: price_cents, date: Date.current + 5.days)
    perform_enqueued_jobs do
      expect(described_class.call(booking: booking, new_availability: new_av, **options).success?).to be true
    end
  end

  def pay_difference
    perform_enqueued_jobs { DifferencePaymentConfirmer.call(payment: group.payments.last) }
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

  it "só avisa depois do pagamento quando o cliente paga a diferença" do
    create(:credit, user: dentist, clinic: clinic, amount_cents: 2_000)
    change_to(20_000)
    expect(ActionMailer::Base.deliveries).to be_empty

    pay_difference
    expect(sent_texts).to all(include("Diferença paga com créditos: R$ 20,00", "Diferença paga: R$ 30,00"))
  end

  it "na troca feita pelo admin, avisa na hora e de novo após o pagamento" do
    change_to(20_000, by_admin: true)
    expect(sent_texts).to all(include("Diferença a pagar no site: R$ 50,00"))

    ActionMailer::Base.deliveries.clear
    pay_difference
    expect(sent_texts).to all(include("Diferença paga: R$ 50,00"))
  end
end
