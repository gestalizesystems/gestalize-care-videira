class Payment < ApplicationRecord
  include MoneyConvertible
  money_field :amount

  has_paper_trail

  # Métodos de captura aceitos no checkout InfinitePay — Pix e cartão de
  # crédito recebem o mesmo tratamento (confirmação, Agenda, crédito etc.).
  CAPTURE_METHODS = %w[pix credit_card].freeze

  belongs_to :clinic
  belongs_to :booking_group

  validates :amount_cents, presence: true, numericality: { greater_than: 0 }
  validates :gateway,      presence: true
  validates :checkout_url, presence: true, if: -> { gateway == "infinitepay" && pending? }

  enum :status, {
    pending:   "pending",
    paid:      "paid",
    failed:    "failed",
    cancelled: "cancelled",
    expired:   "expired"
  }

  scope :pending,  -> { where(status: "pending") }
  scope :expired_unpaid, -> { pending.where("expires_at < ?", Time.current) }

  # Pagamento da diferença de uma troca de turno (a troca só vale depois de pago).
  def slot_change?
    slot_change.present?
  end

  # Diferença paga depois que a troca já havia sido desfeita: virou crédito.
  def slot_change_converted_to_credit?
    slot_change? && slot_change["converted_to_credit"] == true
  end

  # Desfaz a retenção: libera o novo turno e devolve os créditos separados.
  def release_slot_change!(status:)
    with_lock do
      next unless pending? && slot_change?

      update!(status: status)
      held = Availability.find_by(id: slot_change["new_availability_id"])
      held.update!(status: "available") if held&.booked?
      Credit.where(id: slot_change["credit_ids"]).each do |credit|
        credit.update!(used_at: nil, used_on_booking_group: nil)
      end
    end
  end

  def expired?
    expires_at.present? && expires_at < Time.current
  end
end
