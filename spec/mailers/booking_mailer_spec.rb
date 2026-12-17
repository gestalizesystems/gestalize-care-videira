require "rails_helper"

RSpec.describe BookingMailer, type: :mailer do
  describe "#confirmation" do
    let(:group) { create(:booking_group, :confirmed, :with_bookings) }
    let!(:payment) { create(:payment, :paid, booking_group: group, clinic: group.clinic) }
    let(:mail) { described_class.confirmation(group) }

    it "envia para o dentista" do
      expect(mail.to).to eq([ group.dentist.email ])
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
end
