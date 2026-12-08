module GatherPack
  module Digests
    # One thing someone has to do, from a feature's to-do source (see
    # GatherPack::Digests.register_to_do). person is who has to act: the
    # reader or one of their wards. kind is the feature's label ("Forms").
    # text is HTML the feature built with safe_join/content_tag, so anything
    # people typed is already escaped. due is a Date, or nil for no deadline.
    ToDo = Data.define(:person, :kind, :text, :due, :link) do
      def initialize(person:, kind:, text:, due: nil, link: nil)
        super
      end
    end

    # The "To do" section's body for one reader: a heading for the reader
    # ("You"), then one for each ward with something to do, each holding the
    # items grouped by kind, soonest due first.
    class ToDoList
      # items: [order, ToDo] pairs, order being the kind's place.
      def initialize(reader, items)
        @reader = reader
        @items = items
      end

      # The HTML, or nil when there's nothing for the reader or their wards.
      def to_html
        wards = wards_by_id
        groups = @items.group_by { |_order, item| item.person&.id }
        people = [ [ @reader, "You" ] ] + named(wards.values)

        html = people.filter_map do |person, name|
          items = groups[person.id]
          next if items.blank?

          +"<h3>#{ERB::Util.h(name)}</h3>#{kinds(items)}"
        end.join
        html.presence
      end

      private

      # The reader's wards, where people have them.
      def wards_by_id
        wards = @reader.respond_to?(:wards) ? @reader.wards.to_a : []
        wards.reject { |ward| ward.id == @reader.id }.index_by(&:id)
      end

      # Wards in first-name order, each called by first name, or full name
      # where two share a first name.
      def named(wards)
        firsts = wards.map { |ward| comparable(first_name(ward)) }.tally
        wards
          .sort_by { |ward| [ comparable(first_name(ward)), comparable(full_name(ward)) ] }
          .map { |ward| [ ward, firsts[comparable(first_name(ward))] > 1 ? full_name(ward) : first_name(ward) ] }
      end

      def comparable(name)
        name.to_s.strip.downcase
      end

      def first_name(person)
        person.first_name.to_s.strip.presence || full_name(person)
      end

      def full_name(person)
        person.display_name.to_s.strip.presence || [ person.first_name, person.last_name ].map { |part| part.to_s.strip }.compact_blank.join(" ")
      end

      def kinds(items)
        items
          .group_by { |_order, item| item.kind.to_s }
          .sort_by { |kind, pairs| [ pairs.map(&:first).min, kind ] }
          .map { |kind, pairs| "<h4>#{ERB::Util.h(kind)}</h4><ul>#{lines(pairs.map(&:last))}</ul>" }
          .join
      end

      def lines(items)
        items.each_with_index
          .sort_by { |item, index| [ item.due ? 0 : 1, item.due || Date.new, index ] }
          .map { |item, _index| "<li>#{line(item)}</li>" }
          .join
      end

      def line(item)
        text = ERB::Util.h(item.text)
        text = "<a href=\"#{ERB::Util.h(item.link)}\">#{text}</a>" if item.link.present?
        "#{text}, #{item.due ? "due #{item.due.strftime("%a %b %-d")}" : "no deadline"}"
      end
    end
  end
end
