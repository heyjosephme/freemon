class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # What one of an enum's values is called in the interface's language:
  # enums.<model>.<attribute>.<value> in config/locales. Nil for no value.
  def self.enum_label(attribute, value)
    I18n.t("enums.#{model_name.i18n_key}.#{attribute}.#{value}") if value.present?
  end

  # [[label, value], …] for a select, in the enum's own order unless given another.
  def self.enum_choices(attribute, values = public_send(attribute.to_s.pluralize).keys)
    values.map { |value| [ enum_label(attribute, value), value ] }
  end
end
