# frozen_string_literal: true

require "application_system_test_case"

class NavigationTest < ApplicationSystemTestCase
  test "mobile navigation opens via the hamburger toggle" do
    resize_to(:mobile)
    sign_in_as

    assert_selector ".site-nav__toggle"
    assert_no_link "Abmelden"

    find(".site-nav__toggle").click

    assert_link "Logbuch"
    assert_link "Abmelden"
  end

  test "mobile navigation always shows the entries of the dropdowns below their heading" do
    resize_to(:mobile)
    sign_in_as
    find(".site-nav__toggle").click

    assert_equal [ "Logbuch", "Admin", "Meine Daten", "Abrechnung", "Benutzer",
                   "Dokumente", "Reservationsregelung", "Hausordnung", "Abmelden" ],
                 find(".site-nav__menu").text.lines.map(&:strip)
    within(".site-nav__menu") { assert_no_button }
  end

  test "an open mobile navigation pushes the page content down instead of covering it" do
    resize_to(:mobile)
    sign_in_as
    find(".site-nav__toggle").click

    header = find(".site-header").native.rect
    earlier = find_link("‹ Früher").native.rect

    assert_operator header.height, :>, 70, "header did not grow"
    assert_operator earlier.y, :>=, header.y + header.height
  end

  test "on the desktop the calendar comes first and the logout last, all in one line" do
    sign_in_as

    entries = [ find_link("Brüschhüsli"), find_link("Logbuch"), find_button("Admin"),
                find_button("Dokumente"), find_link("Abmelden") ].map { |entry| entry.native.rect }

    entries.each_cons(2) do |left, right|
      assert_operator left.x + left.width, :<=, right.x
      assert_operator right.y, :<, left.y + left.height
    end
  end

  test "on the desktop only one dropdown is open at a time" do
    sign_in_as

    assert_no_link "Meine Daten"

    click_button "Admin"

    assert_link "Meine Daten"
    assert_link "Abrechnung"
    assert_link "Benutzer"

    click_button "Dokumente"

    assert_no_link "Meine Daten"
    assert_link "Reservationsregelung"
    assert_link "Hausordnung"

    send_keys :escape

    assert_no_link "Hausordnung"
  end
end
