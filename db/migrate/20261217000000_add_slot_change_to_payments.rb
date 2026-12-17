# Dados da troca de turno que gerou a cobrança, para avisar cliente e admin
# quando a diferença for paga.
class AddSlotChangeToPayments < ActiveRecord::Migration[7.2]
  def change
    add_column :payments, :slot_change, :jsonb
  end
end
