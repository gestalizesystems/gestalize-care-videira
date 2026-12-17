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

  # Troca para um turno do preço dado e devolve os textos { e-mail => corpo }.
  def change_to(price_cents)
    new_av = create(:availability, clinic: clinic, price_cents: price_cents, date: Date.current + 5.days)
    perform_enqueued_jobs do
      expect(described_class.call(booking: booking, new_availability: new_av).success?).to be true
    end
    mails = ActionMailer::Base.deliveries
    expect(mails.map(&:subject)).to contain_exactly("Reserva alterada — Videira Clinic", "Reserva alterada — #{dentist.name}")
    mails.each { |m| expect(m.html_part.decoded).to include("Reserva alterada") }
    mails.to_h { |m| [ m.to.first, m.text_part.decoded ] }
  end

  it "avisa cliente e admin quando não há diferença de valor" do
    texts = change_to(15_000)

    expect(texts.keys).to contain_exactly(dentist.email, owner.email)
    expect(texts.values).to all(include("Sem diferença de valor."))
  end

  it "informa o crédito gerado na troca por turno mais barato" do
    expect(change_to(10_000).values).to all(include("Crédito gerado: R$ 50,00", "Saldo total de créditos: R$ 50,00"))
  end

  it "informa o crédito usado e o que falta pagar na troca por turno mais caro" do
    create(:credit, user: dentist, clinic: clinic, amount_cents: 2_000)
    texts  = change_to(20_000)
    charge = group.payments.last

    expect(texts.values).to all(include("Diferença paga com créditos: R$ 20,00", "Diferença a pagar: R$ 30,00"))
    expect(texts[dentist.email]).to include("/#{charge.id}")
    expect(texts[owner.email]).not_to include(charge.id)
  end
end
