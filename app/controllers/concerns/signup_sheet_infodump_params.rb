# Lets the sheet's edit form save "Mention in the Weekly Infodump while
# places are open" (SignupsToDo), added to SignupSheetsController's own
# permitted fields. Ignored while Summaries are off, as the form doesn't
# offer it then. Prepended from config/initializers/digests_signups.rb.
module SignupSheetInfodumpParams
  private

  def signup_sheet_params
    return super unless GatherPack::Digests.enabled?

    super.merge(params.require(:signup_sheet).permit(:mention_in_infodump))
  end
end
