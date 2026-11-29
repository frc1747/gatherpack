# Gives a person a token, as TokensController#create does (lines 25-37): build from the
# permitted attributes (line 63), authorize create?, refuse a value already in use, save.
# Token's before_save normalizes the value (rfidify).
#
# The page looks for a duplicate before that normalization, and its redirect goes to the
# holder's token. This compares the raw and the normalized value, so a reader's other
# format of a card already issued is refused too, and doesn't say whose it is. Only after
# create?, so nobody else can test a value. "Already in use" is said only where the
# caller could find that token anyway: it's in policy_scope(Token), or its holder is in
# policy_scope(Person). Any other holder's value gets the refusal a value that can't be
# saved gets, so a manager can't test cards issued outside their reach.
#
# Narrower than the page: only people (its form offers hooks too), and only those in
# policy_scope(Person), as the form's search is, since this result names them.
class Mcp::Tools::AddToken < Mcp::Tool
  include Mcp::TokenRecords

  tool_name "add_token"
  description "Give a person a scan card or tag, as New Token does, for admins and managers; anyone else in view gets \"Not allowed\", and someone you can't see is \"Not found\". " \
    "A value already in use is refused, without saying whose it is, and as \"already in use\" only when its holder is someone you can see. The value is normalized as the page does and returned masked, like list_tokens."
  scope :write
  feature :tokens
  mask_argument :value, with: ->(value) { Mcp::TokenRecords.masked(Token.rfidify(value)) }
  input_schema(
    properties: {
      person_id: { type: "string", description: "The person's ID (per_)" },
      value: { type: "string", description: "What the card or tag carries" }
    },
    required: %w[person_id value],
    closed: true
  )
  output_schema(Mcp::TokenRecords::SCHEMA)

  REFUSED = "That value can't be used".freeze

  def call(person_id:, value:)
    person = ctx.find(Person, person_id)
    token = Token.new(tokenable: person, value: value)
    ctx.authorize!(token, :create?)
    invalid_argument!("The value can't contain line breaks or control characters") if value.match?(Mcp::PunchRecords::SINGLE_LINE_REFUSED)
    refuse_value_in_use!(value)
    save!(token, value)

    changed!(token)
    token_json(token)
  end

  private

  def refuse_value_in_use!(value)
    in_use = Token.where(value: [ value, Token.rfidify(value) ])
    return unless in_use.exists?

    visible = in_use.where(id: ctx.policy_scope(Token).select(:id))
      .or(in_use.where(tokenable_type: "Person", tokenable_id: ctx.policy_scope(Person).select(:id)))
    invalid_argument!(visible.exists? ? "That value is already in use" : REFUSED)
  end

  # Another request may issue the same value in between: the uniqueness error gets
  # the same check, rather than its own message.
  def save!(token, value)
    return if token.save

    refuse_value_in_use!(value) if token.errors.of_kind?(:value, :taken)
    invalid_argument!(token.errors.full_messages.to_sentence)
  end
end
