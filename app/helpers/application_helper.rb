# frozen_string_literal: true

module ApplicationHelper
  # Renders an icon from the shared sprite (app/views/shared/_icon_sprite).
  # The icon is decorative; the interactive parent carries the accessible name.
  def icon(name)
    content_tag(:svg, tag.use(href: "#icon-#{name}"), class: "icon", "aria-hidden": "true")
  end

  def swiss_date(time)
    time.in_time_zone(SwissClock::ZONE).strftime("%d.%m.%Y")
  end

  def duration_tag(seconds)
    days, hours = rounded_hours(seconds).divmod(24)
    whole_hours = days.positive? ? format("%dd %02d", days, hours) : hours.to_i.to_s
    decimals = hour_decimals(seconds)
    tail = decimals.empty? ? "h" : ".#{decimals}h"

    tag.span(safe_join([ whole_hours, tag.span(tail, class: "duration__tail") ]), class: "duration")
  end

  def hour_decimals(seconds)
    format("%.2f", rounded_hours(seconds)).split(".").last.sub(/0+\z/, "")
  end

  def rounded_hours(seconds)
    seconds.fdiv(1.hour.to_i).round(2)
  end
end
