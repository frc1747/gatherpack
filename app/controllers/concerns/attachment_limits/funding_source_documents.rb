module AttachmentLimits
  # Included into Orders::FundingSourcesController, which attaches new
  # documents after saving the source, where a refused one would be left off
  # without a word. Refused documents show on the form instead, and nothing
  # is saved.
  module FundingSourceDocuments
    extend ActiveSupport::Concern

    included do
      before_action :refuse_documents, only: %i[create update]
    end

    private

    def refuse_documents
      files = Array(params.dig(:funding_source, :documents)).compact_blank
      return if files.empty?

      check = AttachmentLimits.check(FundingSource, :documents, files)
      return if check.errors.empty?

      if action_name == "create"
        @funding_source = authorize FundingSource.new(funding_source_params)
      else
        @funding_source.assign_attributes(funding_source_params)
      end
      check.errors.each { |error| @funding_source.errors.add(:documents, error.message) }
      render action_name == "create" ? :new : :edit, status: :unprocessable_entity
    end
  end
end
