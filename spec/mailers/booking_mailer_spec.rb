require "rails_helper"

RSpec.describe BookingMailer, type: :mailer do
  describe "#confirmation" do
    let(:group) { create(:booking_group, :confirmed, :with_bookings) }
    let!(:payment) { create(:payment, :paid, booking_group: group, clinic: group.clinic) }
    let(:mail) { described_class.confirmation(group) }

    it "envia para o dentista" do
      expect(mail.to).to eq([ group.dentist.email ])
    end

    it "anexa o Guia do Consultório em PDF" do
      attachment = mail.attachments["Videira_Clinic_Guia_do_Consultorio.pdf"]

      expect(attachment).to be_present
      expect(attachment.mime_type).to eq("application/pdf")
      expect(attachment.body.decoded).to start_with("%PDF")
    end
  end
end
