# Prepended to Relationship from config/initializers/intake.rb. A guardian
# tie a registration makes (intake_registration set) skips the type's "added
# by" rule and nothing else: that rule asks whether whoever adds the tie
# leads teams both people are on, and a registration's applicants and their
# guardians aren't on its teams until approval. The registration checked the
# type instead when its manager chose it (Intake::Registration
# #guardian_type_addable_by?), so the skip holds only while the type is still
# a guardianship. Relationships made anywhere else are checked as before.
module Intake::RegistrationTie
  extend ActiveSupport::Concern

  prepended do
    attr_accessor :intake_registration
  end

  private

  def permission_check
    return if intake_registration && relationship_type&.guardianship? &&
      intake_registration.guardian_relationship_type_id == relationship_type_id
    super
  end
end
