require "zip"

module PrintQueue
  module PartSize
    # The size of everything a 3MF puts on the plate: the box around its
    # build items, each turned and moved as the item and the components
    # between it and its mesh say.
    #
    # The models are read twice. The first time finds the objects and where
    # they're placed; the second measures each mesh's corners as they go by,
    # so none are kept. Objects can be in other models of the same file,
    # which is how several slicers save them.
    class ThreeMf
      # In millimeters.
      UNITS = { "micron" => 0.001, "millimeter" => 1.0, "centimeter" => 10.0, "inch" => 25.4, "foot" => 304.8, "meter" => 1000.0 }.freeze
      START = "_rels/.rels".freeze
      MODEL_RELATIONSHIP = "http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel".freeze
      USUAL_MODEL = "3D/3dmodel.model".freeze
      # Longer than any id or name inside a real file.
      MAX_NAME = 1.kilobyte

      # A point is a row: x' = x*a + y*d + z*g + j, for a transform written
      # "a b c d e f g h i j k l".
      Transform = Data.define(:turn, :move) do
        def self.parse(text)
          return IDENTITY if text.nil?

          numbers = text.split.map { |number| Float(number) }
          raise Unreadable, "not a transform" unless numbers.size == 12 && numbers.all?(&:finite?)

          new(turn: numbers.first(9), move: numbers.last(3))
        end

        # This one first, then the outer one.
        def then(outer)
          with(turn: turn.each_slice(3).flat_map { |row| outer.turned(row) }, move: outer.turned(move).zip(outer.move).map(&:sum))
        end

        def turned(row)
          x, y, z = row
          3.times.map { |axis| x * turn[axis] + y * turn[axis + 3] + z * turn[axis + 6] }
        end
      end
      IDENTITY = Transform.new(turn: [ 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0 ], move: [ 0.0, 0.0, 0.0 ])

      # An object is a mesh, unless it has components.
      Model = Struct.new(:unit, :objects, :items)
      Placed = Struct.new(:path, :id, :transform)

      # Gives the XML reader an entry's bytes, counted as they're unpacked.
      # The reader goes back over a tag, text or comment each time more of it
      # arrives, so a very long one takes far more time than its length: none
      # may be longer than MAX_PIECE.
      class CountedInput
        MAX_PIECE = 1.megabyte

        def initialize(input, budget)
          @input = input
          @budget = budget
          @since_piece = 0
        end

        def read(length)
          bytes = @input.read(length) or return
          @budget.spend_bytes(bytes.bytesize)
          @since_piece += bytes.bytesize
          raise Unreadable, "a piece is too long" if @since_piece > MAX_PIECE

          bytes
        end

        # The reader got to the end of one.
        def piece_read
          @since_piece = 0
        end
      end

      def initialize(path, budget, depth:, placements:)
        @path = path
        @budget = budget
        @depth = depth
        @placements = placements
        # Objects, components and items, which are kept until they're placed.
        @keep = placements
        @models = {}
        # { model's path => { object id => { turn => [ least move, most move ] } } }
        @meshes = Hash.new { |models, path| models[path] = Hash.new { |objects, id| objects[id] = {} } }
        @low = [ Float::INFINITY ] * 3
        @high = [ -Float::INFINITY ] * 3
      end

      def size
        Zip::File.open(@path.to_s) do |zip|
          @entries = zip.entries.index_by { |entry| entry_key(entry.name) }
          root = root_path
          unit = UNITS[model(root).unit] or raise Unreadable, "unknown unit"
          model(root).items.each { |item| place(item, IDENTITY, 1) }
          @meshes.each { |path, objects| measure(path, objects) }
          @high.zip(@low).map { |high, low| (high - low) * unit }
        end
      end

      private

      # Names in the file ignore case, and may start with a slash.
      def entry_key(name)
        name.to_s.dup.force_encoding(Encoding::UTF_8).scrub.tr("\\", "/").delete_prefix("/").downcase
      end

      def root_path
        target = nil
        if @entries.key?(START)
          each_element(START) do |node|
            target ||= node.attribute("Target") if node.local_name == "Relationship" && node.attribute("Type") == MODEL_RELATIONSHIP
          end
        end
        entry_key(target || USUAL_MODEL)
      end

      # Each element of an entry. A document type is refused as it starts,
      # so nothing it declares is ever used, and nothing outside is fetched.
      def each_element(path)
        entry = @entries[path] or raise Unreadable, "no #{path}"
        entry.get_input_stream do |stream|
          input = CountedInput.new(stream, @budget)
          reader = Nokogiri::XML::Reader.from_io(input, nil, nil, Nokogiri::XML::ParseOptions::NONET)
          while (node = reader.read)
            input.piece_read
            raise Unreadable, "has a document type" if node.node_type == Nokogiri::XML::Reader::TYPE_DOCUMENT_TYPE
            next unless node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT

            @budget.spend_elements
            yield node
          end
        end
      end

      def model(path)
        @models[path] ||= read_model(path)
      end

      def read_model(path)
        model = Model.new("millimeter", {}, [])
        object = nil
        each_element(path) do |node|
          case node.local_name
          when "model" then model.unit = name_in(node, "unit") || model.unit
          when "object"
            keep_one
            model.objects[name_in(node, "id")] = object = []
          when "component"
            keep_one
            object&.push(placed(node, path))
          when "item"
            keep_one
            model.items << placed(node, path)
          end
        end
        model
      end

      # Counted as they're read, so a file of nothing else can't fill the
      # memory first.
      def keep_one
        raise Unreadable, "too many objects" if (@keep -= 1).negative?
      end

      def name_in(node, attribute)
        short(node.attribute(attribute))
      end

      def short(name)
        raise Unreadable, "a name is too long" if name && name.bytesize > MAX_NAME

        name
      end

      def placed(node, path)
        # "p:path", whatever the file calls the namespace.
        _, other = node.attribute_hash.find { |name, _| name == "path" || name.end_with?(":path") }
        Placed.new(other ? entry_key(short(other)) : path, name_in(node, "objectid"), Transform.parse(node.attribute("transform")))
      end

      def place(placed, outer, depth)
        raise Unreadable, "objects too deep" if depth > @depth
        raise Unreadable, "too many objects" if (@placements -= 1).negative?

        components = model(placed.path).objects[placed.id] or raise Unreadable, "no object #{placed.id}"
        transform = placed.transform.then(outer)
        return components.each { |component| place(component, transform, depth + 1) } if components.any?

        # Copies turned the same way differ only in where they are, so the
        # mesh is measured once for them all.
        moves = @meshes[placed.path][placed.id][transform.turn] ||= [ transform.move, transform.move ]
        moves[0] = moves[0].zip(transform.move).map(&:min)
        moves[1] = moves[1].zip(transform.move).map(&:max)
      end

      # The corners inside each object. Extensions have a "vertex" of their
      # own, inside an object or after it, that isn't a corner.
      def measure(path, objects)
        core = turns = depth = nil
        each_element(path) do |node|
          core ||= node.namespace_uri
          turns = nil if turns && node.depth <= depth
          case node.local_name
          when "object"
            turns = objects[node.attribute("id")] if objects.key?(node.attribute("id"))
            depth = node.depth
          when "vertex" then include_corner(node, turns) if turns && node.namespace_uri == core
          end
        end
      end

      def include_corner(node, turns)
        x, y, z = corner(node)
        @budget.spend_elements(turns.size)
        turns.each do |turn, (least, most)|
          axis = 0
          while axis < 3
            at = x * turn[axis] + y * turn[axis + 3] + z * turn[axis + 6]
            low = at + least[axis]
            high = at + most[axis]
            @low[axis] = low if low < @low[axis]
            @high[axis] = high if high > @high[axis]
            axis += 1
          end
        end
      end

      def corner(node)
        %w[x y z].map do |name|
          number = Float(node.attribute(name) || raise(Unreadable, "a corner without #{name}"))
          number.finite? ? number : raise(Unreadable, "not a number")
        end
      end
    end
  end
end
