require "rails_helper"

RSpec.describe AdminBookingGroupCreator, type: :service do
  let(:clinic)       { create(:clinic) }
  let(:dentist)      { create(:user, :dentist, clinic: clinic) }
  let(:availability) { create(:availability, clinic: clinic) }

  it "cria a reserva confirmada e envia a confirmação ao dentista" do
    expect {
      result = described_class.call(availability_ids: [ availability.id ], dentist: dentist)
      expect(result.success?).to be true
      expect(result.value).to be_confirmed
    }.to have_enqueued_mail(BookingMailer, :confirmation).once
  end
end
