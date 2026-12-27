# frozen_string_literal: true

module Accounts
  class ReservationsController < ApplicationController
    before_action :require_reservation_holder

    def index
      past, upcoming = Reservation.overview_for(current_user).order(:start).partition(&:past?)
      @upcoming_reservations = upcoming
      @past_reservations = past.reverse
    end

    private

    def require_reservation_holder
      deny_access unless current_user.may_reserve?
    end
  end
end
