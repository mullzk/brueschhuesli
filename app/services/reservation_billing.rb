# frozen_string_literal: true

class ReservationBilling
  RATE_PER_BLOCK = 15
  RATE_PER_EXTERNAL_NIGHT = 75
  MINIMUM_EXTERNAL_NIGHTS = 1

  def initialize(external:, owner:, blocks:, nights:)
    @external = external
    @owner = owner
    @blocks = blocks
    @nights = nights
  end

  def fee
    return [ @nights, MINIMUM_EXTERNAL_NIGHTS ].max * RATE_PER_EXTERNAL_NIGHT if @external
    return 0 if @owner

    @blocks * RATE_PER_BLOCK
  end
end
