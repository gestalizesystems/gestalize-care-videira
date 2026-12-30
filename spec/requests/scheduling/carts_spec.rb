require "rails_helper"

RSpec.describe "Scheduling::Carts", type: :request do
  let(:clinic)  { create(:clinic) }
  let(:av)      { create(:availability, clinic: clinic) }

  describe "GET /carrinho" do
    it "renders show" do
      get carrinho_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /carrinho/adicionar/:availability_id" do
    it "adds an availability to the cart" do
      post add_to_carrinho_path(availability_id: av.id)
      follow_redirect! if response.redirect?
      expect(session[:cart_ids]).to include(av.id)
    end

    it "alerts when availability is unavailable" do
      av.update!(status: "booked")
      post add_to_carrinho_path(availability_id: av.id)
      expect(flash[:alert]).to include("indisponível")
    end
  end

  describe "DELETE /carrinho/remover/:availability_id" do
    before { post add_to_carrinho_path(availability_id: av.id) }

    it "removes the availability" do
      delete remove_from_carrinho_path(availability_id: av.id)
      expect(session[:cart_ids]).not_to include(av.id)
    end
  end

  describe "contador do Videira Shop" do
    let(:extra) { Extra.create!(clinic: clinic, name: "Luva PP", price_cents: 200) }
    let(:stream) { { "Accept" => "text/vnd.turbo-stream.html" } }

    it "mostra a quantidade e volta ao botão de adicionar ao zerar" do
      2.times { post add_extra_to_carrinho_path(extra_key: extra.id, source: "shop"), headers: stream }
      expect(session[:cart_extras]).to eq(extra.id => 2)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include("shop-extra-#{extra.id}", ">2</span>", "Remover um Luva PP", "shop-cart-badge")

      2.times { delete remove_extra_from_carrinho_path(extra_key: extra.id, source: "shop"), headers: stream }
      expect(session[:cart_extras]).to be_empty
      expect(response.body).to include("Adicionar Luva PP")
      expect(response.body).not_to include("Remover um")
    end

    it "mantém o carrinho atualizando a lista quando a origem não é a loja" do
      post add_extra_to_carrinho_path(extra_key: extra.id), headers: stream
      expect(response.body).to include("cart-items")
    end
  end

  describe "DELETE /carrinho" do
    before { post add_to_carrinho_path(availability_id: av.id) }

    it "clears the cart" do
      delete carrinho_path
      expect(session[:cart_ids]).to be_blank
    end
  end
end
