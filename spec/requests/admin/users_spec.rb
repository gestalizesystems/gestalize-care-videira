require "rails_helper"

RSpec.describe "Admin::Users", type: :request do
  let(:clinic)  { create(:clinic) }
  let(:owner)   { create(:user, :owner, clinic: clinic) }
  let(:dentist) { create(:user, :dentist, clinic: clinic) }

  before { sign_in owner }

  it "avisa o cliente quando o admin adiciona crédito" do
    expect { post add_credit_admin_user_path(dentist), params: { amount: "19.99", in_revenue: "1" } }
      .to have_enqueued_mail(BookingMailer, :credit_issued).once
    expect(Credit.balance_for(user: dentist, clinic: clinic)).to eq(1_999)
  end

  it "avisa o cliente quando o admin remove crédito" do
    create(:credit, user: dentist, clinic: clinic, amount_cents: 5_000)

    expect { delete remove_credit_admin_user_path(dentist), params: { amount: "20", from_revenue: "1" } }
      .to have_enqueued_mail(BookingMailer, :credit_removed).with(dentist, clinic, 2_000).once
    expect(Credit.balance_for(user: dentist, clinic: clinic)).to eq(3_000)
  end

  it "não envia e-mail quando a remoção é recusada" do
    expect { delete remove_credit_admin_user_path(dentist), params: { amount: "20", from_revenue: "1" } }
      .not_to have_enqueued_mail(BookingMailer, :credit_removed)
  end
end
