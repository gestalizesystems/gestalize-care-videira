# Troca de turno aguardando o pagamento da diferença: turnos, valores e créditos
# retidos, para efetivar (ou desfazer) a troca depois.
class AddSlotChangeToPayments < ActiveRecord::Migration[7.2]
  def change
    add_column :payments, :slot_change, :jsonb
  end
end
