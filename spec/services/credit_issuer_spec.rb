require "rails_helper"

RSpec.describe CreditIssuer, type: :service do
  let(:clinic)  { create(:clinic) }
  let(:dentist) { create(:user, :dentist, clinic: clinic) }
  let(:group)   { create(:booking_group, clinic: clinic, dentist: dentist) }

  context "when payment is paid" do
    let!(:payment) { create(:payment, clinic: clinic, booking_group: group, status: "paid", amount_cents: 12_000) }

    it "creates a credit equal to payment amount" do
      result = CreditIssuer.call(booking_group: group)
      expect(result.success?).to be true
      credit = result.value
      expect(credit).to be_a(Credit)
      expect(credit.amount_cents).to eq(12_000)
      expect(credit.user).to eq(dentist)
      expect(credit.source_booking_group).to eq(group)
    end

    it "uses provided reason" do
      result = CreditIssuer.call(booking_group: group, reason: "Custom reason")
      expect(result.value.reason).to eq("Custom reason")
    end

    it "falls back to default reason" do
      result = CreditIssuer.call(booking_group: group)
      expect(result.value.reason).to include("Cancelamento")
    end
  end

  context "quando a reserva usou créditos" do
    let(:group) { create(:booking_group, clinic: clinic, dentist: dentist, subtotal_cents: 17_000, total_cents: 17_000) }

    def use_credit(amount_cents)
      create(:credit, :used, user: dentist, clinic: clinic, amount_cents: amount_cents, used_on_booking_group: group)
    end

    def pay(amount_cents, **attrs)
      create(:payment, :paid, clinic: clinic, booking_group: group, amount_cents: amount_cents, **attrs)
    end

    def refunded
      CreditIssuer.call(booking_group: group).value.amount_cents
    end

    it "devolve a parte paga e a parte em crédito" do
      use_credit(5_000)
      pay(12_000)
      expect(refunded).to eq(17_000)
    end

    it "não devolve de novo o troco do crédito" do
      use_credit(8_000) # 5.000 aplicados + 3.000 já devolvidos como troco
      pay(12_000)
      expect(refunded).to eq(17_000)
    end

    it "não duplica o valor quando a reserva foi paga só com créditos" do
      use_credit(17_000)
      pay(17_000, gateway: "credit")
      expect(refunded).to eq(17_000)
    end

    it "não devolve diferença de troca de turno ainda não paga" do
      use_credit(5_000)
      pay(9_000)
      create(:payment, clinic: clinic, booking_group: group, amount_cents: 3_000)
      expect(refunded).to eq(14_000)
    end

    it "não desconta insumos avulsos não pagos, que não entram no total" do
      pay(17_000)
      create(:payment, clinic: clinic, booking_group: group, amount_cents: 3_000,
             extras: [ { "name" => "Luva", "price_cents" => 3_000, "quantity" => 1 } ])
      expect(refunded).to eq(17_000)
    end

    it "devolve só o pagamento externo se a reserva expirou" do
      group.update!(status: "expired")
      use_credit(5_000)
      pay(12_000)
      expect(refunded).to eq(12_000)
    end
  end

  it "não devolve em dobro após troca para turno mais barato" do
    group.update!(subtotal_cents: 10_000, total_cents: 10_000) # pagou 17.000, já recebeu 7.000
    create(:payment, :paid, clinic: clinic, booking_group: group, amount_cents: 17_000)

    expect(CreditIssuer.call(booking_group: group).value.amount_cents).to eq(10_000)
  end

  context "when payment is pending" do
    let!(:payment) { create(:payment, clinic: clinic, booking_group: group, status: "pending") }

    it "does not create a credit" do
      expect {
        result = CreditIssuer.call(booking_group: group)
        expect(result.success?).to be true
        expect(result.value).to be_nil
      }.not_to change(Credit, :count)
    end
  end

  context "when group has no payment" do
    it "does not create a credit" do
      expect {
        CreditIssuer.call(booking_group: group)
      }.not_to change(Credit, :count)
    end
  end

  context "when booking_group is nil" do
    it "returns failure" do
      result = CreditIssuer.call(booking_group: nil)
      expect(result.failure?).to be true
    end
  end
end
