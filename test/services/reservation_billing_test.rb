# frozen_string_literal: true

require "test_helper"

class ReservationBillingTest < ActiveSupport::TestCase
  test "every block costs 15 CHF" do
    assert_equal 105, billing(blocks: 7).fee
  end

  test "owners pay nothing" do
    assert_equal 0, billing(blocks: 7, owner: true).fee
  end

  test "external use costs 75 CHF per night, also for owners" do
    assert_equal 225, billing(external: true, blocks: 7, nights: 3).fee
    assert_equal 225, billing(external: true, blocks: 7, nights: 3, owner: true).fee
  end

  test "external use costs at least one night" do
    assert_equal 75, billing(external: true, blocks: 1, nights: 0).fee
  end

  private

  def billing(external: false, owner: false, blocks: 0, nights: 0)
    ReservationBilling.new(external: external, owner: owner, blocks: blocks, nights: nights)
  end
end
