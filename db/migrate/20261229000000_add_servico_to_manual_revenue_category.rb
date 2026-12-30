class AddServicoToManualRevenueCategory < ActiveRecord::Migration[7.2]
  def up
    remove_check_constraint :manual_revenue_entries, name: "manual_revenue_entries_category_check"
    add_check_constraint :manual_revenue_entries, "category IN ('turno', 'insumo', 'servico')",
                         name: "manual_revenue_entries_category_check"
  end

  def down
    remove_check_constraint :manual_revenue_entries, name: "manual_revenue_entries_category_check"
    add_check_constraint :manual_revenue_entries, "category IN ('turno', 'insumo')",
                         name: "manual_revenue_entries_category_check"
  end
end
