require "rails_helper"

RSpec.describe BookingMailer, type: :mailer do
  describe "#confirmation" do
    let(:group) { create(:booking_group, :confirmed, :with_bookings) }
    let!(:payment) { create(:payment, :paid, booking_group: group, clinic: group.clinic) }
    let(:mail) { described_class.confirmation(group) }

    it "envia para o dentista" do
      expect(mail.to).to eq([ group.dentist.email ])
    end

    it "informa o pagamento com o valor no formato brasileiro" do
      expect(mail.subject).to eq("Reserva confirmada — Videira Clinic")
      expect(mail.html_part.decoded).to include("Reserva confirmada!", "Total pago:</strong> R$ 300,00")
      expect(mail.text_part.decoded).to include("Reserva confirmada!", "Total pago: R$ 300,00")
    end

    context "quando a reserva foi criada pelo admin" do
      let!(:payment) { create(:payment, :paid, gateway: "admin", booking_group: group, clinic: group.clinic) }

      it "confirma a reserva sem afirmar que houve pagamento" do
        expect(mail.subject).to eq("Reserva confirmada — Videira Clinic")
        [ mail.html_part, mail.text_part ].each do |part|
          expect(part.decoded).to include("Reserva confirmada!")
          expect(part.decoded).to match(/Valor:(<\/strong>)? R\$ 300,00/)
          expect(part.decoded).not_to match(/Pagamento confirmado|Total pago/)
        end
      end
    end

    context "com a senha da porta configurada" do
      around do |example|
        original = ENV["CLINIC_DOOR_CODE"]
        ENV["CLINIC_DOOR_CODE"] = "0000#"
        example.run
      ensure
        ENV["CLINIC_DOOR_CODE"] = original
      end

      it "informa a senha no HTML e no texto" do
        expect(mail.html_part.decoded).to include("Senha da porta da clínica:</strong> 0000#")
        expect(mail.text_part.decoded).to include("Senha da porta da clínica: 0000#")
      end
    end

    it "omite o aviso quando a senha não está configurada" do
      original = ENV.delete("CLINIC_DOOR_CODE")

      expect(mail.html_part.decoded).not_to include("Senha da porta")
      expect(mail.text_part.decoded).not_to include("Senha da porta")
    ensure
      ENV["CLINIC_DOOR_CODE"] = original
    end

    it "anexa o Guia do Consultório em PDF" do
      attachment = mail.attachments["Videira_Clinic_Guia_do_Consultorio.pdf"]

      expect(attachment).to be_present
      expect(attachment.mime_type).to eq("application/pdf")
      expect(attachment.body.decoded).to start_with("%PDF")
    end
  end

  describe "e-mails de crédito" do
    let(:clinic) { create(:clinic) }
    let(:user)   { create(:user, :dentist, clinic: clinic) }
    let!(:credit) { create(:credit, user: user, clinic: clinic, amount_cents: 5_000) }

    it "informa o crédito adicionado e o saldo" do
      create(:credit, user: user, clinic: clinic, amount_cents: 2_000)
      mail = described_class.credit_issued(user, credit)

      expect(mail.to).to eq([ user.email ])
      expect(mail.html_part.decoded).to include("R$ 50,00", "Saldo total de créditos:</strong> R$ 70,00")
      expect(mail.text_part.decoded).to include("R$ 50,00", "Saldo total de créditos: R$ 70,00")
    end

    it "informa o crédito removido e o saldo" do
      mail = described_class.credit_removed(user, clinic, 3_000)

      expect(mail.to).to eq([ user.email ])
      expect(mail.html_part.decoded).to include("R$ 30,00", "Saldo total de créditos:</strong> R$ 50,00")
      expect(mail.text_part.decoded).to include("R$ 30,00", "Saldo total de créditos: R$ 50,00")
    end
  end

  describe "e-mails de cancelamento" do
    let(:group)  { create(:booking_group, :cancelled, :with_bookings) }
    let!(:owner) { create(:user, :owner, clinic: group.clinic) }
    let(:credit) { create(:credit, user: group.dentist, clinic: group.clinic, amount_cents: 17_000) }

    before do
      create(:credit, user: group.dentist, clinic: group.clinic, amount_cents: 5_000)
      create(:credit, :used, user: group.dentist, clinic: group.clinic, amount_cents: 9_000)
    end

    it "informa ao cliente o crédito gerado e o saldo total" do
      credit
      mail = described_class.cancellation(group, credit)

      expect(mail.to).to eq([ group.dentist.email ])
      expect(mail.html_part.decoded).to include("Crédito gerado:</strong> R$ 170,00", "Saldo total de créditos:</strong> R$ 220,00")
      expect(mail.text_part.decoded).to include("Crédito gerado: R$ 170,00", "Saldo total de créditos: R$ 220,00")
    end

    it "informa ao admin o crédito gerado e o saldo do cliente" do
      credit
      mail = described_class.admin_cancellation_notification(group, credit)

      expect(mail.to).to eq([ owner.email ])
      expect(mail.html_part.decoded).to include("Crédito gerado:</strong> R$ 170,00", "Saldo total de créditos do cliente:</strong> R$ 220,00")
      expect(mail.text_part.decoded).to include("Crédito gerado: R$ 170,00", "Saldo total de créditos do cliente: R$ 220,00")
    end

    it "não menciona crédito gerado quando não houve" do
      expect(described_class.cancellation(group).text_part.decoded).not_to include("Crédito gerado")
      expect(described_class.admin_cancellation_notification(group).text_part.decoded).to include("Crédito gerado: nenhum")
    end
  end
end
