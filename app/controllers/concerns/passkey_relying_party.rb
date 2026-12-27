# frozen_string_literal: true

module PasskeyRelyingParty
  extend ActiveSupport::Concern

  private

  def relying_party
    WebAuthn::RelyingParty.new(id: request.host, allowed_origins: [ request.base_url ], name: "Brüschhüsli")
  end
end
