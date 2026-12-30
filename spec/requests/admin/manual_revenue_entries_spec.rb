require "rails_helper"

RSpec.describe "Admin::ManualRevenueEntries", type: :request do
  let(:clinic)  { create(:clinic) }
  let(:owner)   { create(:user, :owner, clinic: clinic) }
  let(:dentist) { create(:user, :dentist, clinic: clinic, name: "Dra. Ana") }
  let(:month)   { Date.current.strftime("%Y-%m") }

  before { sign_in owner }

  def add_revenue(category, amount)
    post admin_manual_revenue_entries_path,
         params: { client_id: dentist.id, amount: amount, category: category, month: month }
  end

  it "oferece Serviço como motivo da receita" do
    get admin_root_path
    expect(response.body).to include('<option value="servico">Serviço</option>')
  end

  it "soma o serviço na receita total, sem misturar com turnos ou insumos" do
    add_revenue("servico", "80,00")
    add_revenue("insumo", "20,00")
    expect(ManualRevenueEntry.pluck(:category)).to contain_exactly("servico", "insumo")

    get admin_root_path(month: month)
    expect(response.body).to include("Receita total do mês</p>\n    <p class=\"text-2xl font-medium text-vdc-success\">R$ 100,00")
    expect(response.body).to include("Receita de insumos do mês</p>\n    <p class=\"text-2xl font-medium text-vdc-success\">R$ 20,00")
    expect(response.body).to include("Serviços:</p>")
  end

  it "troca o card de créditos do mês pelo de serviços, que abre a lista de serviços" do
    add_revenue("servico", "80,00")
    add_revenue("servico", "45,50")
    add_revenue("turno", "150,00")

    get admin_root_path(month: month)
    expect(response.body).not_to include("Créditos do mês")
    expect(response.body).to include("Receita de serviços do mês</p>\n    <p class=\"text-2xl font-medium text-vdc-success\">R$ 125,50")
    expect(response.body).to include("monthly-servicos-modal", "Serviços do mês —", "R$ 80,00", "R$ 45,50", "por #{owner.name}")
  end

  it "mostra o motivo no histórico do cliente" do
    add_revenue("servico", "80,00")
    get admin_user_path(dentist)
    expect(response.body).to include("Lançamento manual — Serviço")
  end

  it "recusa motivo desconhecido" do
    add_revenue("outro", "10,00")
    expect(ManualRevenueEntry.count).to eq(0)
  end
end
