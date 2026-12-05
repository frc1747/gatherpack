class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class
  before_create :maybe_assign_id
  validate :neat_ids_found

  # Ransack 6 checks associations whenever a search form draws a field, so a
  # model that doesn't list any would raise. Default to none searchable.
  def self.ransackable_associations(auth_object = nil)
    []
  end

  def identifier_name
    try(:display_name) || try(:name) || try(:title) || try(:id)
  end

  def to_combobox_display
    identifier_name
  end

  def identifier_icon
    "circle-question"
  end

  def method_missing(method_name, *args, &block)
    if method_name.to_s.end_with?("_nid=")
      relationship = method_name.to_s.chomp("_nid=")
      assign_global_id(relationship, args.first)
    elsif method_name.to_s.end_with?("_nids=")
      relationship = method_name.to_s.chomp("_nids=")
      assign_global_ids(relationship, args.first)
    elsif method_name.to_s.end_with?("_nid")
      relationship = method_name.to_s.chomp("_nid")
      send(relationship)&.neat_id&.to_s
    elsif method_name.to_s.end_with?("_nids")
      relationship = method_name.to_s.chomp("_nids")
      send(relationship)&.map { |model| model.neat_id.to_s }
    else
      super
    end
  end

  def respond_to_missing?(method_name, include_private = false)
    method_name.to_s.end_with?("_nid=") || method_name.to_s.end_with?("_nids=") || super
  end

  # The _nid and _nids attributes last given an id that matched no record.
  def unfound_neat_id_attributes
    unfound_neat_ids.keys
  end

  def reload(*)
    @unfound_neat_ids = nil
    super
  end

  private

  # An id that matches no record (or no model at all) leaves the association
  # as it was and makes the record invalid, so the save fails with a message.
  def assign_global_id(relationship, gid)
    unfound_neat_ids.delete("#{relationship}_nid")
    return nil unless gid.present?
    model = find_neat_id(gid)
    if model
      send("#{relationship}=", model)
    else
      unfound_neat_ids["#{relationship}_nid"] = gid
      nil
    end
  end

  def assign_global_ids(relationship, gids)
    unfound_neat_ids.delete("#{relationship}_nids")
    gids = Array.wrap(gids)
    models = gids.map { |gid| find_neat_id(gid) }.compact
    if models.size == gids.size
      send("#{relationship}=", models)
    else
      unfound_neat_ids["#{relationship}_nids"] = gids
      nil
    end
  end

  def find_neat_id(gid)
    NeatIds.find(gid)
  rescue NeatIds::Error
    nil
  end

  def unfound_neat_ids
    @unfound_neat_ids ||= {}
  end

  def neat_ids_found
    unfound_neat_ids.each_key { |attribute| errors.add(attribute.to_sym, "doesn't match any record") }
  end

  def maybe_assign_id
    self.id = SecureRandom.uuid if self.id.blank?
  end
end
