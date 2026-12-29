# The 3D preview of a part, on top of config/importmap.rb. Not preloaded: the
# browser gets these the first time someone presses View in 3D.
pin "print_queue/model_viewer", preload: false
pin "print_queue/three_mf", preload: false
pin "print_queue/zip", preload: false
pin "three", preload: false # @0.188.0
