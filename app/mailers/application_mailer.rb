class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAILER_FROM", "no-reply@example.com")
  layout "mailer"
  helper ApplicationHelper
end
