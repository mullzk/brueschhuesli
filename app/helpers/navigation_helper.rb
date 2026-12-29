# frozen_string_literal: true

module NavigationHelper
  def admin_nav_links
    {
      "Meine Daten" => (account_path if current_user.may_edit_own_account?),
      "Abrechnung" => (abrechnung_jahresstatistik_path if current_user.may_see_billing?),
      "Benutzer" => (users_path if current_user.may_see_user_list?)
    }.compact
  end

  def document_nav_links
    {
      "Reservationsregelung" => "/reservationsregelung_2024.pdf",
      "Hausordnung" => "/hausordnung.pdf"
    }
  end
end
