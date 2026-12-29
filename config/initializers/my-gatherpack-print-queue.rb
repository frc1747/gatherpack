# The 3D print queue on the My GatherPack home page. The core knows nothing
# of it; this adds the to-dos, the print team's count of requests waiting for
# someone, and a Your 3D prints block. It has no flag of its own: it shows
# while both features are on.
Rails.application.config.to_prepare do
  MyGatherpack.register_section(:print_queue, partial: "my_gatherpack/todo_row", column: :todo, position: 25,
    enabled: -> { PrintQueue.enabled? }, items: -> { my_gatherpack_print_queue_items })
  # Rows of their own, because Got it is done from Home.
  MyGatherpack.register_section(:print_queue_ready, partial: "print_queue/my_gatherpack_ready_row", column: :todo, position: 25,
    enabled: -> { PrintQueue.enabled? }, items: -> { my_gatherpack_print_queue_ready_items })
  MyGatherpack.register_section(:print_queue_waiting, partial: "print_queue/my_gatherpack_waiting", column: :side, position: 12,
    enabled: -> { PrintQueue.enabled? })
  MyGatherpack.register_section(:your_3d_prints, partial: "print_queue/my_gatherpack_prints", column: :side, position: 13,
    enabled: -> { PrintQueue.enabled? })
end
