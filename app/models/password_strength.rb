# frozen_string_literal: true

module PasswordStrength
  ALWAYS_WEAK_UP_TO = 7
  NEVER_WEAK_FROM = 12
  MIN_CLASSES = 3

  module_function

  def weak?(password)
    return true if password.length <= ALWAYS_WEAK_UP_TO
    return false if password.length >= NEVER_WEAK_FROM

    character_classes(password) < MIN_CLASSES
  end

  def character_classes(password)
    password.each_char.map { |char| character_class(char) }.uniq.size
  end

  def character_class(char)
    case char
    when /\p{Ll}/ then :lowercase
    when /\p{Lu}/ then :uppercase
    when /\p{Nd}/ then :digit
    else :other
    end
  end
end
