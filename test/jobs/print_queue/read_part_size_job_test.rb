require "test_helper"
require "support/print_queue_world"
require "support/print_queue_models"

class PrintQueue::ReadPartSizeJobTest < ActiveJob::TestCase
  include PrintQueueWorld
  include PrintQueueModels

  setup { @world = build_print_queue_world }

  test "a new STL or 3MF has its size read; a STEP or an extra file doesn't" do
    with_print_queue(@world) do
      print_request = nil
      assert_enqueued_jobs 2, only: PrintQueue::ReadPartSizeJob do
        print_request = draft_print_request(@world, parts: [ { name: "A" }, { name: "B", file: "cube.3mf" }, { name: "C", file: "block.step" } ])
        PrintQueue::Actions.add_file(print_request.print_parts.first, print_upload("drawing.pdf"), by: @world.requester)
      end
      assert_predicate file_of(print_request), :reading_size?
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)

      sizes = print_request.reload.print_parts.map { |part| part.current_file.outer_size&.map(&:to_f) }
      assert_equal [ [ 20.0 ] * 3, [ 20.0 ] * 3, nil ], sizes
      assert print_request.print_parts.none? { |part| part.current_file.reading_size? }
    end
  end

  test "a new version is read too" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob) do
        PrintQueue::Actions.replace_file(print_request.print_parts.first, model_upload(binary_stl(3, 40, 5), "new.stl"), by: @world.requester)
      end
      assert_equal [ 3, 40, 5 ], file_of(print_request).outer_size
    end
  end

  test "a duplicate brings its size along, and is read when it had none" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      assert_enqueued_jobs(1, only: PrintQueue::ReadPartSizeJob) { PrintQueue::Actions.duplicate(print_request, by: @world.requester) }
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)

      assert_no_enqueued_jobs(only: PrintQueue::ReadPartSizeJob) do
        copy = PrintQueue::Actions.duplicate(print_request.reload, by: @world.requester)
        assert_equal [ 20, 20, 20 ], file_of(copy).outer_size
      end
    end
  end

  test "a file that can't be read stays blank, and isn't tried again" do
    with_print_queue(@world) do
      bad = three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ], prolog: "<!DOCTYPE model>"))
      print_request = draft_print_request(@world, parts: [])
      PrintQueue::Actions.add_part(print_request, {}, by: @world.requester, upload: model_upload(bad, "bad.3mf"))
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)

      assert_nil file_of(print_request).outer_size
      assert_no_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)
      travel(PrintFile::READING_TIME + 1.second) { assert_not file_of(print_request).reading_size? }
      PrintQueue::Actions.submit(print_request.reload, by: @world.requester)
      assert print_request.reload.open?
    end
  end

  test "a file removed or cleared before it's read is left alone" do
    with_print_queue(@world) do
      removed, cleared = 2.times.map { draft_print_request(@world) }
      file_of(removed).destroy!
      blob = file_of(cleared).file.blob
      blob.service.delete(blob.key)
      assert_nothing_raised { perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob) }
      assert_no_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)
      assert_nil file_of(cleared).outer_size
    end
  end

  private

  def file_of(print_request)
    PrintRequest.find(print_request.id).print_parts.first.current_file
  end
end
