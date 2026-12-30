# The managed lists of the 3D print queue and their starting rows.
module PrintQueue
  module Lists
    MATERIALS = [ "PLA", "PETG", "ABS", "ASA", "TPU (flexible)", "Nylon" ].freeze
    COLORS = %w[Black White Gray Red Blue].freeze
    STRENGTHS = [
      { name: "Just for looks", description: "Models, mockups, test fits", layer_height: 0.2, walls: 2, infill_percent: 10 },
      { name: "Normal", description: "Most parts", layer_height: 0.2, walls: 3, infill_percent: 20 },
      { name: "Strong", description: "Takes load or hits", layer_height: 0.2, walls: 5, infill_percent: 40 }
    ].freeze
    NOZZLE_TYPES = %w[Stainless Hardened Brass].freeze
    PICKUP_PLACES = [
      { name: "Print shelf", handed_over: false },
      { name: "Handed to them", handed_over: true }
    ].freeze

    module_function

    def models
      [ PrintMaterial, PrintColor, PrintStrength, PrintNozzleType, PrintPickupPlace ]
    end

    # { table => its starting rows }: a name or a hash of attributes each.
    # CreatePrintQueueLists fills all of these, so a list whose table came
    # later isn't among them: its own migration fills it.
    def starting_rows
      { print_materials: MATERIALS, print_colors: COLORS, print_strengths: STRENGTHS, print_pickup_places: PICKUP_PLACES }
    end

    # Fills any of the lists that is empty with its starting rows.
    def seed!
      rows = starting_rows.merge(print_nozzle_types: NOZZLE_TYPES)
      models.each { |model| model.seed_defaults!(rows.fetch(model.table_name.to_sym)) }
    end
  end
end
