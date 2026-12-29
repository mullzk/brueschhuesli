# frozen_string_literal: true

module AbrechnungHelper
  # In Excel formats, "_x" leaves a gap as wide as "x". Filling in for missing
  # decimals this way keeps whole hours aligned across rows.
  EXCEL_HOUR_FORMATS_BY_DECIMALS = %w[0_._0_0 0.0_0 0.00].freeze

  def excel_hours_format(seconds)
    EXCEL_HOUR_FORMATS_BY_DECIMALS.fetch(hour_decimals(seconds).length)
  end
end
