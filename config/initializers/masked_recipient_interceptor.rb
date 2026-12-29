# frozen_string_literal: true

Rails.application.config.after_initialize do
  # Development already redirects every mail (dev_mail_interceptor.rb).
  unless Rails.env.development?
    # Reading the address here makes a typo abort the boot, not the first mail.
    MaskedRecipientInterceptor.masked_recipient
    ActionMailer::Base.register_interceptor(MaskedRecipientInterceptor)
  end
end
