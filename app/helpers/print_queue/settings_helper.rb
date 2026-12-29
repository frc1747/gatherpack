module PrintQueue::SettingsHelper
  # Stands in for a setting so its picker draws the value the form holds.
  PrintSetting = Struct.new(:setting_key, :name, :value, :default_value, keyword_init: true)

  def print_setting_input(key, value)
    setting = Settings.get(key)
    registered = Settings.input_for(key)
    field = PrintSetting.new(setting_key: key, name: setting.name, value: value, default_value: setting.default_value)
    SettingInput.class_for(registered.kind).new(field, registered.options)
  end
end
