import "@typespec/http";
import "@typespec/openapi";
import "@typespec/openapi3";

using Http;
using OpenAPI;

/**
 * All the Pokémon data you'll ever need in one place, easily accessible through a modern free open-source RESTful API.
 *
 * ## What is this?
 *
 * This is a full RESTful API linked to an extensive database detailing everything about the Pokémon main game series.
 *
 * We've covered everything from Pokémon to Berry Flavors.
 *
 * ## Where do I start?
 *
 * We have awesome [documentation](https://pokeapi.co/docs/v2) on how to use this API. It takes minutes to get started.
 *
 * This API will always be publicly available and will never require any extensive setup process to consume.
 *
 * Created by [**Paul Hallett**](https://github.com/phalt) and other [**PokéAPI contributors**](https://github.com/PokeAPI/pokeapi#contributing) around the world. Pokémon and Pokémon character names are trademarks of Nintendo.
 */
@service(#{ title: "PokéAPI" })
@info(#{ version: "2.10.0" })
@server("https://pokeapi.co")
@tagMetadata(#[
  #{
    name: "pokemon",
    description: "Pokémon are the creatures that inhabit the world of the Pokémon games. They can be caught using Pokéballs and trained by battling with other Pokémon. Each Pokémon belongs to a specific species but may take on a variant which makes it differ from other Pokémon of the same species, such as base stats, available abilities and typings. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9mon_(species)) for greater detail.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9mon",
      description: "Find more info here",
    },
  },
  #{
    name: "evolution",
    description: "Evolution is a process in which a Pokémon changes into a different species of Pokémon.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/Evolution",
      description: "Find more info here",
    },
  },
  #{
    name: "berries",
    description: "Berries can be soft or hard. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Category:Berries_by_firmness) for greater detail.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/Berry",
      description: "Find more info here",
    },
  },
  #{
    name: "items",
    description: "An item is an object in the games which the player can pick up, keep in their bag, and use in some manner. They have various uses, including healing, powering up, helping catch Pokémon, or to access a new area.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/Item",
      description: "Find more info here",
    },
  },
  #{
    name: "machines",
    description: "Machines are the representation of items that teach moves to Pokémon. They vary from version to version, so it is not certain that one specific TM or HM corresponds to a single Machine.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/TM",
      description: "Find more info here",
    },
  },
  #{
    name: "location",
    description: "Locations that can be visited within the games. Locations make up sizable portions of regions, like cities or routes.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/List_of_locations_by_index_number",
      description: "Find more info here",
    },
  },
  #{
    name: "contest",
    description: "Pokémon Contests are a type of competition often contrasted with Pokémon battles and held in Contest Halls",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9mon_Contest",
      description: "Find more info here",
    },
  },
  #{
    name: "moves",
    description: "Moves are the skills of Pokémon in battle. In battle, a Pokémon uses one move each turn. Some moves (including those learned by Hidden Machine) can be used outside of battle as well, usually for the purpose of removing obstacles or exploring new areas.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/List_of_locations_by_name",
      description: "Find more info here",
    },
  },
  #{ name: "encounters" },
  #{
    name: "games",
    description: "The Pokémon games are all video games in the Pokémon franchise.",
    externalDocs: #{
      url: "https://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9mon_games",
      description: "Find more info here",
    },
  },
  #{ name: "utility" }
])
namespace PokeApi;

model AbilityChange {
  /** The version group in which the previous effect of this ability originated. */
  version_group: VersionGroupSummary;

  /** The previous effect of this ability listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: AbilityChangeEffectText[];
}

model AbilityChangeEffectText {
  /** The localized effect text for an API resource in a specific language. */
  @maxLength(6000) effect: string;

  /** The language this effect is in. */
  language: LanguageSummary;
}

model AbilityDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** Whether or not this ability originated in the main series of the video games. */
  is_main_series?: boolean;

  /** The generation this ability originated in. */
  generation: GenerationSummary;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: AbilityName[];

  /** The effect of this ability listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: AbilityEffectText[];

  /** The list of previous effects this ability has had across version groups. */
  @visibility(Lifecycle.Read) effect_changes: AbilityChange[];

  /** The flavor text of this ability listed in different languages. */
  @visibility(Lifecycle.Read) flavor_text_entries: AbilityFlavorText[];

  /** A list of Pokémon that could potentially have this ability. */
  @visibility(Lifecycle.Read) pokemon: AbilityPokemonDetail[];
}

model AbilityEffectText {
  /** The localized effect text for an API resource in a specific language. */
  @maxLength(6000) effect: string;

  /** The localized effect text in brief. */
  @maxLength(300) short_effect: string;

  /** The language this effect is in. */
  language: LanguageSummary;
}

model AbilityFlavorText {
  /** The localized name for an API resource in a specific language. */
  flavor_text: string;

  /** The language this text resource is in. */
  language: LanguageSummary;

  /** The version group that uses this flavor text. */
  version_group: VersionGroupSummary;
}

model AbilityName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model AbilityPokemonDetail {
  /** Whether or not this a hidden ability for the referenced Pokémon. */
  is_hidden?: boolean;

  /** Pokémon have 3 ability 'slots' which hold references to possible abilities they could have. This is the slot of this ability for the referenced pokemon. */
  @minValue(1) @maxValue(3) slot: integer;

  /** The Pokémon this ability could belong to. */
  pokemon: PokemonSummary;
}

model AbilitySummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model BerryDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** Time it takes the tree to grow one stage, in hours. Berry trees go through four of these growth stages before they can be picked. */
  @minValue(0) @maxValue(32767) growth_time?: integer | null;

  /** The maximum number of these berries that can grow on one tree in Generation IV. */
  @minValue(0) @maxValue(15) max_harvest?: integer | null;

  /** The power of the move "Natural Gift" when used with this Berry. */
  @minValue(0) @maxValue(32767) natural_gift_power?: integer | null;

  /** The size of this Berry, in millimeters. */
  @minValue(0) @maxValue(32767) size?: integer | null;

  /** The smoothness of this Berry, used in making Pokéblocks or Poffins. */
  @minValue(20) @maxValue(60) smoothness?: integer | null;

  /** The speed at which this Berry dries out the soil as it grows. A higher rate means the soil dries more quickly. */
  @minValue(4) @maxValue(35) soil_dryness?: integer | null;

  /** The firmness of this berry, used in making Pokéblocks or Poffins. */
  @oneOf firmness: BerryFirmnessSummary | null;

  /** A list of references to each flavor a berry can have and the potency of each of those flavors in regard to this berry. */
  @visibility(Lifecycle.Read) flavors: BerryFlavorMap[];

  /** Berries are actually items. This is a reference to the item specific data for this berry. */
  item: ItemSummary;

  /** The type inherited by "Natural Gift" when used with this Berry. */
  @oneOf natural_gift_type: TypeSummary | null;
}

model BerryFirmnessDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of the berries with this firmness. */
  @visibility(Lifecycle.Read) berries: BerrySummary[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: BerryFirmnessName[];
}

model BerryFirmnessName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model BerryFirmnessSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model BerryFlavorBerryMap {
  /** How powerful the referenced flavor is for this berry. */
  @minValue(0) @maxValue(32767) potency: integer;

  /** The berry with the referenced flavor. */
  berry: BerrySummary;
}

model BerryFlavorDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of the berries with this flavor. */
  @visibility(Lifecycle.Read) berries: BerryFlavorBerryMap[];

  /** The contest type that correlates with this berry flavor. */
  contest_type: ContestTypeSummary;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: BerryFlavorName[];
}

model BerryFlavorMap {
  /** How powerful the referenced flavor is for this berry. */
  @minValue(0) @maxValue(32767) potency: integer;

  /** The referenced berry flavor. */
  flavor: BerryFlavorSummary;
}

model BerryFlavorName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model BerryFlavorSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model BerrySummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model CharacteristicDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model CharacteristicDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The remainder of the highest stat/IV divided by 5. */
  gene_modulo: integer;

  /** The possible values of the highest stat that would result in a Pokémon recieving this characteristic when divided by 5. */
  @visibility(Lifecycle.Read) possible_values: integer[];

  /** The stat which results in this characteristic. */
  highest_stat: StatSummary;

  /** The descriptions of this characteristic listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: CharacteristicDescription[];
}

model CharacteristicSummary {
  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model ContestEffectDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The base number of hearts the user of this move gets. */
  @minValue(0) @maxValue(32767) appeal: integer;

  /** The base number of hearts the user's opponent loses. */
  @minValue(0) @maxValue(32767) jam: integer;

  /** The result of this contest effect listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: ContestEffectEffectText[];

  /** The flavor text of this contest effect listed in different languages. */
  @visibility(Lifecycle.Read) flavor_text_entries: ContestEffectFlavorText[];
}

model ContestEffectEffectText {
  /** The localized effect text for an API resource in a specific language. */
  @maxLength(6000) effect: string;

  /** The language this effect is in. */
  language: LanguageSummary;
}

model ContestEffectFlavorText {
  /** The localized flavor text for an API resource in a specific language. */
  @maxLength(500) flavor_text: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model ContestEffectSummary {
  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model ContestTypeDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The berry flavor that correlates with this contest type. */
  @visibility(Lifecycle.Read) berry_flavor: BerryFlavorSummary;

  /** The name of this contest type listed in different languages. */
  @visibility(Lifecycle.Read) names: ContestTypeName[];
}

model ContestTypeName {
  /** The name for this contest. */
  @maxLength(200) name: string;

  /** The color associated with this contest's name. */
  @maxLength(10) color: string;

  /** The language that this name is in. */
  language: LanguageSummary;
}

model ContestTypeSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model CurrencyDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: CurrencyName[];
}

model CurrencyName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model CurrencySummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model EggGroupDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: EggGroupName[];

  /** A list of all Pokémon species that are members of this egg group. */
  @visibility(Lifecycle.Read) pokemon_species: PokemonSpeciesSummary[];
}

model EggGroupName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model EggGroupSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model EncounterConditionDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of possible values for this encounter condition. */
  @visibility(Lifecycle.Read) values: EncounterConditionValueSummary[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: EncounterConditionName[];
}

model EncounterConditionName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model EncounterConditionSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model EncounterConditionValueDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The condition this encounter condition value pertains to. */
  condition: EncounterConditionSummary;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: EncounterConditionValueName[];
}

model EncounterConditionValueName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model EncounterConditionValueSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model EncounterMethodDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A good value for sorting. */
  @minValue(-1) @maxValue(32767) order?: integer | null;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: EncounterMethodName[];
}

model EncounterMethodName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model EncounterMethodSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model EncounterPokemonDetail {
  /** The minimum number of perfect IVs, or null if unspecified. */
  @minValue(0) @maxValue(6) min_perfect_ivs?: integer | null;

  /** Whether the encountered Pokémon is always shiny. */
  always_shiny?: boolean;

  /** Whether the encountered Pokémon can never be shiny. */
  never_shiny?: boolean;

  /** Whether the encountered Pokémon is an alpha Pokémon. */
  is_alpha?: boolean;
}

model EvolutionChainDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The item that a Pokémon would be holding when mating that would trigger the egg hatching a baby Pokémon rather than a basic Pokémon. */
  @oneOf baby_trigger_item: ItemSummary | null;

  /** The base chain link object. Each link contains evolution details for a Pokémon in the chain. Each link references the next Pokémon in the natural evolution order. */
  @visibility(Lifecycle.Read) chain: EvolutionChainLink;
}

model EvolutionChainLink {
  /** Whether or not this link is for a baby Pokémon. This would only ever be true on the base link. */
  is_baby: boolean;

  /** The Pokémon species at this point in the evolution chain. */
  species: PokemonSpeciesSummary;

  /** All details regarding the specific details of the referenced Pokémon species evolution. */
  evolution_details: PokemonEvolution[];

  /** A List of chain objects. */
  @visibility(Lifecycle.Read) evolves_to: EvolutionChainLink[];
}

model EvolutionChainSummary {
  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model EvolutionConditionExpression {
  /** Evaluatable RPN condition expression using evolution variables (e.g. 'EC 100 % 0 ==') */
  expression: string;

  /** Percentage chance of evolution under this condition (0-100) */
  percentage_chance: float64 | null;

  /** Evolution variables referenced in the expression */
  variables: EvolutionVariableSummary[];
}

model EvolutionTriggerDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: EvolutionTriggerName[];

  /** A list of pokemon species that result from this evolution trigger. */
  @visibility(Lifecycle.Read) pokemon_species: PokemonSpeciesSummary[];
}

model EvolutionTriggerName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model EvolutionTriggerSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model EvolutionVariableDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model EvolutionVariableDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The symbol used for this variable in evolution condition expressions. */
  @maxLength(10) symbol: string;

  /** The data type of this variable. */
  @maxLength(20) data_type?: string;

  /** The source of the variable value. */
  @maxLength(20) source?: string;

  /** The version group in which this variable was introduced. */
  version_group: VersionGroupSummary;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: EvolutionVariableName[];

  /** The description of this resource listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: EvolutionVariableDescription[];
}

model EvolutionVariableName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model EvolutionVariableSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model Experience {
  /** The level gained. */
  @minValue(1) @maxValue(100) level: integer;

  /** The amount of experience required to reach the referenced level. */
  @minValue(0) @maxValue(2147483647) experience: integer;
}

model GenderDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of Pokémon species that can be this gender and how likely it is that they will be. */
  @visibility(Lifecycle.Read) pokemon_species_details: GenderPokemonSpecies[];

  /** A list of Pokémon species that required this gender in order for a Pokémon to evolve into them. */
  @visibility(Lifecycle.Read) required_for_evolution: PokemonSpeciesSummary[];
}

model GenderPokemonSpecies {
  /** The chance of this Pokémon being female, in eighths; or -1 for genderless. */
  rate: integer;

  /** A Pokémon species that can be the referenced gender. */
  pokemon_species: PokemonSpeciesSummary;
}

model GenderSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model GenerationDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of abilities that were introduced in this generation. */
  @visibility(Lifecycle.Read) abilities: AbilitySummary[];

  /** The main region travelled in this generation. */
  main_region: RegionSummary;

  /** A list of moves that were introduced in this generation. */
  @visibility(Lifecycle.Read) moves: MoveSummary[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: GenerationName[];

  /** A list of Pokémon species that were introduced in this generation. */
  @visibility(Lifecycle.Read) pokemon_species: PokemonSpeciesSummary[];

  /** A list of types that were introduced in this generation. */
  @visibility(Lifecycle.Read) types: TypeSummary[];

  /** A list of version groups that were introduced in this generation. */
  @visibility(Lifecycle.Read) version_groups: VersionGroupSummary[];
}

model GenerationName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model GenerationSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model GrowthRateDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model GrowthRateDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The formula used to calculate the rate at which the Pokémon species gains level. */
  @maxLength(500) formula: string;

  /** The descriptions of this characteristic listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: GrowthRateDescription[];

  /** A list of levels and the amount of experienced needed to atain them based on this growth rate. */
  @visibility(Lifecycle.Read) levels: Experience[];

  /** A list of Pokémon species that gain levels at this growth rate. */
  @visibility(Lifecycle.Read) pokemon_species: PokemonSpeciesSummary[];
}

model GrowthRateSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model ItemAttributeDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model ItemAttributeDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The description of this item attribute listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: ItemAttributeDescription[];

  /** A list of items that have this attribute. */
  @visibility(Lifecycle.Read) items: ItemSummary[];

  /** The name of this item attribute listed in different languages. */
  @visibility(Lifecycle.Read) names: ItemAttributeName[];
}

model ItemAttributeName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model ItemAttributeSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model ItemCategoryDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of items that are a part of this category. */
  @visibility(Lifecycle.Read) items: ItemSummary[];

  /** The name of this item category listed in different languages. */
  @visibility(Lifecycle.Read) names: ItemCategoryName[];

  /** The pocket items in this category would be put in. */
  pocket: ItemPocketSummary;
}

model ItemCategoryName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model ItemCategorySummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model ItemDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The power of the move Fling when used with this item. */
  @minValue(0) @maxValue(130) fling_power?: integer | null;

  /** The effect of the move Fling when used with this item. */
  @oneOf fling_effect: ItemFlingEffectSummary | null;

  /** A list of attributes this item has. */
  @visibility(Lifecycle.Read) attributes: ItemAttributeSummary[];

  /** The category of items this item falls into. */
  category: ItemCategorySummary;

  /** The effect of this ability listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: ItemEffectText[];

  /** The flavor text of this ability listed in different languages. */
  @visibility(Lifecycle.Read) flavor_text_entries: ItemFlavorText[];

  /** A list of game indices relevent to this item by generation. */
  @visibility(Lifecycle.Read) game_indices: ItemGameIndex[];

  /** Purchase and sell prices by currency and version group. Prices may be null when the item cannot be bought or sold. */
  @visibility(Lifecycle.Read) prices: ItemPrice[];

  /** The name of this item listed in different languages. */
  @visibility(Lifecycle.Read) names: ItemName[];

  /** A list of Pokémon that might be found in the wild holding this item. */
  @visibility(Lifecycle.Read) held_by_pokemon: PokemonHeldItem[];

  /** A set of sprites used to depict this item in the game. */
  @visibility(Lifecycle.Read) sprites: ItemSprites;

  /** An evolution chain this item requires to produce a bay during mating. */
  @visibility(Lifecycle.Read) @oneOf baby_trigger_for: EvolutionChainSummary | null;

  /** A list of the machines related to this item. */
  @visibility(Lifecycle.Read) machines: ItemMachine[];
}

model ItemEffectText {
  /** The localized effect text for an API resource in a specific language. */
  @maxLength(6000) effect: string;

  /** The localized effect text in brief. */
  @maxLength(300) short_effect: string;

  /** The language this effect is in. */
  language: LanguageSummary;
}

model ItemFlavorText {
  /** The localized flavor text for an API resource in a specific language. */
  text: string;

  /** The version group which uses this flavor text. */
  version_group: VersionGroupSummary;

  /** The language this name is in. */
  language: LanguageSummary;
}

model ItemFlingEffectDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The result of this fling effect listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: ItemFlingEffectEffectText[];

  /** A list of items that have this fling effect. */
  @visibility(Lifecycle.Read) items: ItemSummary[];
}

model ItemFlingEffectEffectText {
  /** The localized effect text for an API resource in a specific language. */
  @maxLength(6000) effect: string;

  /** The language this effect is in. */
  language: LanguageSummary;
}

model ItemFlingEffectSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model ItemGameIndex {
  /** The internal id of an API resource within game data. */
  @minValue(0) @maxValue(2147483647) game_index: integer;

  /** The generation relevent to this game index. */
  generation: GenerationSummary;
}

model ItemMachine {
  /** The machine that teaches a move from an item. */
  machine: MachineSummary;

  /** The version group of this specific machine. */
  version_group: VersionGroupSummary;
}

model ItemName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model ItemPocketDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of item categories that are relevant to this item pocket. */
  @visibility(Lifecycle.Read) categories: ItemCategorySummary[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: ItemPocketName[];
}

model ItemPocketName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model ItemPocketSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model ItemPrice {
  /** The purchase price in this currency and version group, or null if unavailable. */
  @minValue(0) @maxValue(2147483647) purchase_price?: integer | null;

  /** The sell price in this currency and version group, or null if unavailable. */
  @minValue(0) @maxValue(2147483647) sell_price?: integer | null;

  /** The currency used for this price. */
  currency: CurrencySummary;

  /** The version group to which this price applies. */
  version_group: VersionGroupSummary;
}

model ItemSprites {
  /** The default depiction of this item. */
  default: string | null;
}

model ItemSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model LanguageDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** Whether or not the games are published in this language. */
  official?: boolean;

  /** The two-letter ISO 639-1 language code. Multiple PokéAPI language records may share this code. */
  @maxLength(10) iso639: string;

  /** The two-letter ISO 3166-1 alpha-2 code of the country or region associated with this language record. Multiple PokéAPI language records may share this code. */
  @maxLength(2) iso3166: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: LanguageName[];
}

model LanguageName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model LanguageSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model LocationAreaDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The internal id of an API resource within game data. */
  @minValue(0) @maxValue(2147483647) game_index: integer;

  /** A list of methods in which Pokémon may be encountered in this area and how likely the method will occur depending on the version of the game. */
  @visibility(Lifecycle.Read) encounter_method_rates: LocationAreaEncounterRate[];

  /** The region this location area can be found in. */
  location: LocationSummary;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: LocationAreaName[];

  /** A list of Pokémon that can be encountered in this area along with version specific details about the encounter. */
  @visibility(Lifecycle.Read) pokemon_encounters: LocationAreaPokemonEncounter[];
}

model LocationAreaEncounterDetail {
  /** The lowest level the Pokémon could be encountered at. */
  min_level: integer;

  /** The highest level the Pokémon could be encountered at. */
  max_level: integer;

  /** Percent chance that this encounter will occur. */
  chance?: integer;

  /** The method by which this encounter happens. */
  method?: EncounterMethodSummary;

  /** A list of condition values that must be in effect for this encounter to occur. */
  @visibility(Lifecycle.Read) condition_values: EncounterConditionValueSummary[];

  /** Additional properties of the encountered Pokémon, or null if unspecified. */
  @visibility(Lifecycle.Read) @oneOf pokemon_details: EncounterPokemonDetail | null;
}

model LocationAreaEncounterRate {
  /** The method in which Pokémon may be encountered in an area.. */
  encounter_method: EncounterMethodSummary;

  /** The chance of the encounter to occur on a version of the game. */
  version_details: LocationAreaEncounterVersionDetail[];
}

model LocationAreaEncounterVersionDetail {
  /** The chance of an encounter to occur. */
  rate: integer;

  /** The version of the game in which the encounter can occur with the given chance. */
  version: VersionSummary;
}

model LocationAreaName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model LocationAreaPokemonEncounter {
  /** The Pokémon being encountered. */
  pokemon: PokemonSummary;

  /** A list of versions and encounters with Pokémon that might happen in the referenced location area. */
  version_details: LocationAreaPokemonEncounterVersion[];
}

model LocationAreaPokemonEncounterVersion {
  /** The game version this encounter happens in. */
  version: VersionSummary;

  /** The total percentage of all encounter potential. */
  max_chance: integer;

  /** A list of encounters and their specifics. */
  encounter_details: LocationAreaEncounterDetail[];
}

model LocationAreaSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model LocationDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The region this location can be found in. */
  @oneOf region: RegionSummary | null;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: LocationName[];

  /** A list of game indices relevent to this location by generation. */
  @visibility(Lifecycle.Read) game_indices: LocationGameIndex[];

  /** Areas that can be found within this location. */
  @visibility(Lifecycle.Read) areas: LocationAreaSummary[];
}

model LocationGameIndex {
  /** The internal id of an API resource within game data. */
  @minValue(0) @maxValue(2147483647) game_index: integer;

  /** The generation relevent to this game index. */
  generation: GenerationSummary;
}

model LocationName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model LocationSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MachineDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The TM or HM item that corresponds to this machine. */
  item: ItemSummary;

  /** The version group that this machine applies to. */
  version_group: VersionGroupSummary;

  /** The move that is taught by this machine. */
  move: MoveSummary;
}

model MachineSummary {
  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MoveBattleStyleDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: MoveBattleStyleName[];
}

model MoveBattleStyleName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveBattleStyleSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MoveChange {
  /** The percent value of how likely this move is to be successful. */
  @minValue(0) @maxValue(100) accuracy?: integer | null;

  /** The base power before the listed version group, or null if power did not change. */
  @minValue(0) @maxValue(250) power?: integer | null;

  /** Power points. The number of times this move can be used. */
  @minValue(0) @maxValue(40) pp?: integer | null;

  /** The percent value of how likely it is this moves effect will take effect. */
  effect_chance: integer | null;

  /** The effect of this move listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: MoveEffectEffectText[];

  /** The elemental type of this move. */
  @oneOf type: TypeSummary | null;

  /** The version group in which these move stat values were in effect. */
  version_group: VersionGroupSummary;
}

model MoveComboUsage {
  /** A list of moves to use before this move. */
  use_before: MoveSummary[] | null;

  /** A list of moves to use after this move. */
  use_after: MoveSummary[] | null;
}

model MoveCombos {
  /** A detail of moves this move can be used before or after, granting additional appeal points in contests. */
  normal: MoveComboUsage;

  /** A detail of moves this move can be used before or after, granting additional appeal points in super contests. */
  super: MoveComboUsage;
}

model MoveDamageClassDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveDamageClassDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The description of this resource listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: MoveDamageClassDescription[];

  /** A list of moves that fall into this damage class. */
  @visibility(Lifecycle.Read) moves: MoveSummary[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: MoveDamageClassName[];
}

model MoveDamageClassName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveDamageClassSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MoveDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The percent value of how likely this move is to be successful. */
  @minValue(0) @maxValue(100) accuracy?: integer | null;

  /** The percent value of how likely it is this moves effect will happen. */
  effect_chance: integer | null;

  /** Power points. The number of times this move can be used. */
  @minValue(0) @maxValue(40) pp?: integer | null;

  /** A value between -8 and 8. Sets the order in which moves are executed during battle. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Priority) for greater detail. */
  @minValue(-8) @maxValue(8) priority?: integer | null;

  /** The base power of this move, or null if it has no fixed base power. */
  @minValue(0) @maxValue(32767) power?: integer | null;

  /** A detail of normal and super contest combos that require this move. */
  @visibility(Lifecycle.Read) @oneOf contest_combos: MoveCombos | null;

  /** The type of appeal this move gives a Pokémon when used in a contest. */
  @oneOf contest_type: ContestTypeSummary | null;

  /** The effect the move has when used in a contest. */
  @oneOf contest_effect: ContestEffectSummary | null;

  /** The type of damage the move inflicts on the target, e.g. physical. */
  damage_class: MoveDamageClassSummary;

  /** The effect of this move listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: MoveEffectEffectText[];

  /** The list of previous effects this move has had across version groups of the games. */
  @visibility(Lifecycle.Read) effect_changes: MoveEffectChange[];

  /** The generation in which this move was introduced. */
  generation: GenerationSummary;

  /** Metadata about this move */
  @visibility(Lifecycle.Read) @oneOf meta: MoveMeta | null;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: MoveName[];

  /** A list of move resource value changes across version groups of the game. */
  @visibility(Lifecycle.Read) past_values: MoveChange[];

  /** A list of stats this moves effects and how much it effects them. */
  @visibility(Lifecycle.Read) stat_changes: MoveMetaStatChange[];

  /** The effect the move has when used in a super contest. */
  @oneOf super_contest_effect: SuperContestEffectSummary | null;

  /** The type of target that will receive the effects of the attack. */
  target: MoveTargetSummary;

  /** The elemental type of this move. */
  type: TypeSummary;

  /** A list of the machines that teach this move. */
  @visibility(Lifecycle.Read) machines: ItemMachine[];

  /** The flavor text of this move listed in different languages. */
  @visibility(Lifecycle.Read) flavor_text_entries: MoveFlavorText[];

  /** List of Pokemon that can learn the move */
  @visibility(Lifecycle.Read) learned_by_pokemon: PokemonSummary[];
}

model MoveEffectChange {
  /** The version group in which the previous effect of this ability originated. */
  version_group: VersionGroupSummary;

  /** The previous effect of this ability listed in different languages. */
  @visibility(Lifecycle.Read) effect_entries: MoveEffectChangeEffectText[];
}

model MoveEffectChangeEffectText {
  /** The localized effect text for an API resource in a specific language. */
  @maxLength(6000) effect: string;

  /** The language this effect is in. */
  language: LanguageSummary;
}

model MoveEffectEffectText {
  /** The localized effect text for an API resource in a specific language. */
  @maxLength(6000) effect: string;

  /** The localized effect text in brief. */
  @maxLength(300) short_effect: string;

  /** The language this effect is in. */
  language: LanguageSummary;
}

model MoveFlavorText {
  /** The localized flavor text for an api resource in a specific language. */
  flavor_text: string;

  /** The language this name is in. */
  language: LanguageSummary;

  /** The version group that uses this flavor text. */
  version_group: VersionGroupSummary;
}

model MoveLearnMethodDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveLearnMethodDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: MoveLearnMethodName[];

  /** The description of this resource listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: MoveLearnMethodDescription[];

  /** A list of version groups where moves can be learned through this method. */
  @visibility(Lifecycle.Read) version_groups: VersionGroupSummary[];
}

model MoveLearnMethodName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveLearnMethodSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MoveMeta {
  /** The status ailment this move inflicts on its target. */
  ailment: MoveMetaAilmentSummary;

  /** The category of move this move falls under, e.g. damage or ailment. */
  category: MoveMetaCategorySummary;

  /** The minimum number of times this move hits. Null if it always only hits once. */
  @minValue(2) @maxValue(6) min_hits?: integer | null;

  /** The maximum number of times this move hits. Null if it always only hits once. */
  @minValue(2) @maxValue(10) max_hits?: integer | null;

  /** The minimum number of turns this move continues to take effect. Null if it always only lasts one turn. */
  @minValue(2) @maxValue(15) min_turns?: integer | null;

  /** The maximum number of turns this move continues to take effect. Null if it always only lasts one turn. */
  @minValue(2) @maxValue(15) max_turns?: integer | null;

  /** HP drain (if positive) or Recoil damage (if negative), in percent of damage done. */
  @minValue(-100) @maxValue(100) drain?: integer | null;

  /** The amount of hp gained by the attacking Pokemon, in percent of it's maximum HP. */
  @minValue(-100) @maxValue(100) healing?: integer | null;

  /** Critical hit rate bonus. */
  @minValue(0) @maxValue(8) crit_rate?: integer | null;

  /** The likelihood this attack will cause an ailment. */
  @minValue(0) @maxValue(100) ailment_chance?: integer | null;

  /** The likelihood this attack will cause the target Pokémon to flinch. */
  @minValue(0) @maxValue(100) flinch_chance?: integer | null;

  /** The likelihood this attack will cause a stat change in the target Pokémon. */
  @minValue(0) @maxValue(100) stat_chance?: integer | null;
}

model MoveMetaAilmentDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of moves that cause this ailment. */
  @visibility(Lifecycle.Read) moves: MoveSummary[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: MoveMetaAilmentName[];
}

model MoveMetaAilmentName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveMetaAilmentSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MoveMetaCategoryDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveMetaCategoryDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The description of this resource listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: MoveMetaCategoryDescription[];

  /** A list of moves that fall into this category. */
  @visibility(Lifecycle.Read) moves: MoveSummary[];
}

model MoveMetaCategorySummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MoveMetaStatChange {
  /** The amount of change. */
  @minValue(-6) @maxValue(6) change: integer;

  /** The stat being affected. */
  stat: StatSummary;
}

model MoveName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveStatChange {
  /** The maximum amount of change to the referenced stat. */
  @minValue(-6) @maxValue(6) change: integer;

  /** The move causing the change. */
  move: MoveSummary;
}

model MoveSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model MoveTargetDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveTargetDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The description of this resource listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: MoveTargetDescription[];

  /** A list of moves that that are directed at this target. */
  @visibility(Lifecycle.Read) moves: MoveSummary[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: MoveTargetName[];
}

model MoveTargetName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model MoveTargetSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model NatureBattleStylePreference {
  /** Chance of using the move, in percent, if HP is under one half. */
  @minValue(0) @maxValue(100) low_hp_preference: integer;

  /** Chance of using the move, in percent, if HP is over one half. */
  @minValue(0) @maxValue(100) high_hp_preference: integer;

  /** The move battle style. */
  move_battle_style: MoveBattleStyleSummary;
}

model NatureDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The stat decreased by 10% in Pokémon with this nature. */
  @oneOf decreased_stat: StatSummary | null;

  /** The stat increased by 10% in Pokémon with this nature. */
  @oneOf increased_stat: StatSummary | null;

  /** The flavor liked by Pokémon with this nature. */
  @oneOf likes_flavor: BerryFlavorSummary | null;

  /** The flavor hated by Pokémon with this nature. */
  @oneOf hates_flavor: BerryFlavorSummary | null;

  /** A list of Pokéathlon stats this nature effects and how much it effects them. */
  @visibility(Lifecycle.Read) pokeathlon_stat_changes: NaturePokeathlonStat[];

  /** A list of battle styles and how likely a Pokémon with this nature is to use them in the Battle Palace or Battle Tent. */
  @visibility(Lifecycle.Read) move_battle_style_preferences: NatureBattleStylePreference[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: NatureName[];
}

model NatureName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model NaturePokeathlonStat {
  /** The amount of change. */
  @minValue(-2) @maxValue(2) max_change: integer;

  /** The stat being affected. */
  pokeathlon_stat: PokeathlonStatSummary;
}

model NatureSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PaginatedAbilitySummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: AbilitySummary[];
}

model PaginatedBerryFirmnessSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: BerryFirmnessSummary[];
}

model PaginatedBerryFlavorSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: BerryFlavorSummary[];
}

model PaginatedBerrySummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: BerrySummary[];
}

model PaginatedCharacteristicSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: CharacteristicSummary[];
}

model PaginatedContestEffectSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: ContestEffectSummary[];
}

model PaginatedContestTypeSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: ContestTypeSummary[];
}

model PaginatedCurrencySummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: CurrencySummary[];
}

model PaginatedEggGroupSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: EggGroupSummary[];
}

model PaginatedEncounterConditionSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: EncounterConditionSummary[];
}

model PaginatedEncounterConditionValueSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: EncounterConditionValueSummary[];
}

model PaginatedEncounterMethodSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: EncounterMethodSummary[];
}

model PaginatedEvolutionChainSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: EvolutionChainSummary[];
}

model PaginatedEvolutionTriggerSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: EvolutionTriggerSummary[];
}

model PaginatedEvolutionVariableSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: EvolutionVariableSummary[];
}

model PaginatedGenderSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: GenderSummary[];
}

model PaginatedGenerationSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: GenerationSummary[];
}

model PaginatedGrowthRateSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: GrowthRateSummary[];
}

model PaginatedItemAttributeSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: ItemAttributeSummary[];
}

model PaginatedItemCategorySummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: ItemCategorySummary[];
}

model PaginatedItemFlingEffectSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: ItemFlingEffectSummary[];
}

model PaginatedItemPocketSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: ItemPocketSummary[];
}

model PaginatedItemSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: ItemSummary[];
}

model PaginatedLanguageSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: LanguageSummary[];
}

model PaginatedLocationAreaSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: LocationAreaSummary[];
}

model PaginatedLocationSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: LocationSummary[];
}

model PaginatedMachineSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MachineSummary[];
}

model PaginatedMoveBattleStyleSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MoveBattleStyleSummary[];
}

model PaginatedMoveDamageClassSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MoveDamageClassSummary[];
}

model PaginatedMoveLearnMethodSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MoveLearnMethodSummary[];
}

model PaginatedMoveMetaAilmentSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MoveMetaAilmentSummary[];
}

model PaginatedMoveMetaCategorySummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MoveMetaCategorySummary[];
}

model PaginatedMoveSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MoveSummary[];
}

model PaginatedMoveTargetSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: MoveTargetSummary[];
}

model PaginatedNatureSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: NatureSummary[];
}

model PaginatedPalParkAreaSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PalParkAreaSummary[];
}

model PaginatedPokeathlonStatSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokeathlonStatSummary[];
}

model PaginatedPokedexSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokedexSummary[];
}

model PaginatedPokemonColorSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokemonColorSummary[];
}

model PaginatedPokemonFormSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokemonFormSummary[];
}

model PaginatedPokemonHabitatSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokemonHabitatSummary[];
}

model PaginatedPokemonShapeSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokemonShapeSummary[];
}

model PaginatedPokemonSpeciesSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokemonSpeciesSummary[];
}

model PaginatedPokemonSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: PokemonSummary[];
}

model PaginatedRegionSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: RegionSummary[];
}

model PaginatedStatSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: StatSummary[];
}

model PaginatedSuperContestEffectSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: SuperContestEffectSummary[];
}

model PaginatedTypeSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: TypeSummary[];
}

model PaginatedVersionGroupSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: VersionGroupSummary[];
}

model PaginatedVersionSummaryList {
  /** The total number of resources available from this API. */
  count: integer;

  /** The URL for the next page in the list, or null if there is no next page. */
  next?: url | null;

  /** The URL for the previous page in the list, or null if there is no previous page. */
  previous?: url | null;

  /** A list of API resources on this page. */
  results: VersionSummary[];
}

model PalParkAreaDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: PalParkAreaName[];

  /** A list of Pokémon encountered in thi pal park area along with details. */
  @visibility(Lifecycle.Read) pokemon_encounters: PalParkEncounter[];
}

model PalParkAreaName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PalParkAreaSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PalParkEncounter {
  /** The base score given to the player when this Pokémon is caught during a pal park run. */
  @minValue(0) @maxValue(32767) base_score?: integer | null;

  /** The base rate for encountering this Pokémon in this pal park area. */
  @minValue(0) @maxValue(32767) rate: integer;

  /** The Pokémon species being encountered. */
  pokemon_species: PokemonSpeciesSummary;
}

model PokeapiMetaResponse {
  /** The deployment time as a Unix timestamp string. */
  deploy_date: string | null;

  /** The source commit hash used for this deployment. */
  hash: string | null;

  /** The deployment tag, or null if the deployment has no tag. */
  tag: string | null;
}

model PokeathlonStatAffectingNature {
  /** The maximum amount of change to the referenced Pokéathlon stat. */
  @minValue(-2) @maxValue(2) max_change: integer;

  /** The nature causing the change. */
  nature: NatureSummary;
}

model PokeathlonStatAffectingNatures {
  /** A list of natures and how they change the referenced Pokéathlon stat. */
  increase: PokeathlonStatAffectingNature[];

  /** A list of natures and how they change the referenced Pokéathlon stat. */
  decrease: PokeathlonStatAffectingNature[];
}

model PokeathlonStatDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A detail of natures which affect this Pokéathlon stat positively or negatively. */
  @visibility(Lifecycle.Read) affecting_natures: PokeathlonStatAffectingNatures;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: PokeathlonStatName[];
}

model PokeathlonStatName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokeathlonStatSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokedexDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokedexDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** Whether or not this Pokédex originated in the main series of the video games. */
  is_main_series?: boolean;

  /** The description of this resource listed in different languages. */
  @visibility(Lifecycle.Read) descriptions: PokedexDescription[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: PokedexName[];

  /** A list of Pokémon catalogued in this Pokédex and their indexes. */
  @visibility(Lifecycle.Read) pokemon_entries: PokemonDexNumber[];

  /** The region this Pokédex catalogues Pokémon for. */
  @oneOf region: RegionSummary | null;

  /** A list of version groups this Pokédex is relevant to. */
  @visibility(Lifecycle.Read) version_groups: VersionGroupSummary[];
}

model PokedexName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokedexSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokemonAbility {
  /** Whether or not this is a hidden ability. */
  is_hidden?: boolean;

  /** The slot this ability occupies in this Pokémon species. */
  @minValue(1) @maxValue(3) slot: integer;

  /** The ability the Pokémon may have. */
  ability: AbilitySummary;
}

model PokemonAbilityPast {
  /** Whether or not this is a hidden ability. */
  is_hidden?: boolean;

  /** The slot this ability occupies in this Pokémon species. */
  @minValue(1) @maxValue(3) slot: integer;

  /** The ability the Pokémon may have. */
  @oneOf ability: AbilitySummary | null;
}

model PokemonColorDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: PokemonColorName[];

  /** A list of the Pokémon species that have this color. */
  @visibility(Lifecycle.Read) pokemon_species: PokemonSpeciesSummary[];
}

model PokemonColorName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokemonColorSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokemonCries {
  /** The latest depiction of this Pokémon's cry. */
  latest: string | null;

  /** The legacy depiction of this Pokémon's cry. */
  legacy: string | null;
}

model PokemonDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The base experience gained for defeating this Pokémon. */
  @minValue(0) @maxValue(32767) base_experience?: integer | null;

  /** The height of this Pokémon in decimetres. */
  @minValue(0) @maxValue(32767) height?: integer | null;

  /** Set for exactly one Pokémon used as the default for each species. */
  is_default?: boolean;

  /** Order for sorting. Almost national order, except families are grouped together. */
  @minValue(-1) @maxValue(32767) order?: integer | null;

  /** The weight of this Pokémon in hectograms. */
  @minValue(0) @maxValue(32767) weight?: integer | null;

  /** A list of abilities this Pokémon could potentially have. */
  @visibility(Lifecycle.Read) abilities: PokemonAbility[];

  /** A list of details showing abilities this pokémon had in previous generations */
  @visibility(Lifecycle.Read) past_abilities: PokemonPastAbility[];

  /** A list of forms this Pokémon can take on. */
  @visibility(Lifecycle.Read) forms: PokemonFormSummary[];

  /** A list of game indices relevent to Pokémon item by generation. */
  @visibility(Lifecycle.Read) game_indices: PokemonGameIndex[];

  /** A list of items this Pokémon may be holding when encountered. */
  @visibility(Lifecycle.Read) held_items: PokemonHeldItemSummary[];

  /** A link to a list of location areas, as well as encounter details pertaining to specific versions. */
  @visibility(Lifecycle.Read) location_area_encounters: string;

  /** A list of moves along with learn methods and level details pertaining to specific version groups. */
  @visibility(Lifecycle.Read) moves: PokemonMove[];

  /** The species this Pokémon belongs to. */
  species: PokemonSpeciesSummary;

  /** A set of sprites used to depict this Pokémon in the game. A visual representation of the various sprites can be found at <a href='https://github.com/PokeAPI/sprites#sprites'>PokeAPI/sprites</a> */
  @visibility(Lifecycle.Read) sprites: PokemonSprites;

  /** A set of cries used to depict this Pokémon in the game. A visual representation of the various cries can be found at <a href='https://github.com/PokeAPI/cries#cries'>PokeAPI/cries</a> */
  @visibility(Lifecycle.Read) cries: PokemonCries;

  /** A list of base stat values for this Pokémon. */
  @visibility(Lifecycle.Read) stats: PokemonStat[];

  /** A list of details showing stats this pokémon had in previous generations */
  @visibility(Lifecycle.Read) past_stats: PokemonPastStat[];

  /** A list of details showing types this Pokémon has. */
  @visibility(Lifecycle.Read) types: PokemonType[];

  /** A list of details showing types this pokémon had in previous generations */
  @visibility(Lifecycle.Read) past_types: PokemonPastType[];
}

model PokemonDexEntry {
  /** The index number within the Pokédex. */
  entry_number: integer;

  /** The Pokédex the referenced Pokémon species can be found in. */
  pokedex: PokedexSummary;
}

model PokemonDexNumber {
  /** The index of this Pokémon species entry within the Pokédex. */
  entry_number: integer;

  /** The Pokémon species being encountered. */
  pokemon_species: PokemonSpeciesSummary;
}

model PokemonEncounterDetailResponse {
  /** Percent chance that this encounter will occur. */
  chance: integer;

  /** A list of condition values that must be in effect for this encounter to occur. */
  condition_values: EncounterConditionValueSummary[];

  /** The highest level the Pokémon could be encountered at. */
  max_level: integer;

  /** The method by which this encounter happens. */
  method: EncounterMethodSummary;

  /** The lowest level the Pokémon could be encountered at. */
  min_level: integer;
}

model PokemonEncounterResponse {
  /** The location area the referenced Pokémon can be encountered in. */
  location_area: LocationAreaSummary;

  /** A list of versions and encounters with the referenced Pokémon that might happen. */
  version_details: PokemonEncounterVersionDetailResponse[];
}

model PokemonEncounterVersionDetailResponse {
  /** The game version this encounter happens in. */
  version: VersionSummary;

  /** The total percentage of all encounter potential. */
  max_chance: integer;

  /** A list of encounters and their specifics. */
  encounter_details: PokemonEncounterDetailResponse[];
}

model PokemonEvolution {
  /** The version group in which these evolution requirements apply. */
  version_group: VersionGroupSummary;

  /** Whether the evolution is considered as the expected evolution in a main series game. Each unique Pokémon variety of a line capable of evolution should have exactly one 'default' evolution. For example, the Meowth species has three default evolutions as there are three distinct varieties it can evolve into: Persian, Alolan Persian, and Perrserker. */
  is_default?: boolean;

  /** The item required to cause evolution this into Pokémon species. */
  @oneOf item: ItemSummary | null;

  /** The type of event that triggers evolution into this Pokémon species. */
  trigger: EvolutionTriggerSummary;

  /** The id of the gender of the evolving Pokémon species must be in order to evolve into this Pokémon species. */
  gender?: integer | null;

  /** The item the evolving Pokémon species must be holding during the evolution trigger event to evolve into this Pokémon species. */
  @oneOf held_item: ItemSummary | null;

  /** The move that must be known by the evolving Pokémon species during the evolution trigger event in order to evolve into this Pokémon species. */
  @oneOf known_move: MoveSummary | null;

  /** The evolving Pokémon species must know a move with this type during the evolution trigger event in order to evolve into this Pokémon species. */
  @oneOf known_move_type: TypeSummary | null;

  /** The location the evolution must be triggered at. */
  @oneOf location: LocationSummary | null;

  /** The minimum required level of the evolving Pokémon species to evolve into this Pokémon species. */
  @minValue(1) @maxValue(100) min_level?: integer | null;

  /** The minimum required level of happiness the evolving Pokémon species to evolve into this Pokémon species. */
  @minValue(0) @maxValue(255) min_happiness?: integer | null;

  /** The minimum required level of beauty the evolving Pokémon species to evolve into this Pokémon species. */
  @minValue(0) @maxValue(255) min_beauty?: integer | null;

  /** The minimum required level of affection the evolving Pokémon species to evolve into this Pokémon species. */
  @minValue(0) @maxValue(255) min_affection?: integer | null;

  /** Whether or not you need to be near a Moss Rock or Icy Rock to evolve into this Pokémon species. */
  near_special_rock?: boolean;

  /** Whether or not multiplayer link play is needed to evolve into this Pokémon species (e.g. Union Circle). */
  needs_multiplayer?: boolean;

  /** Whether or not it must be raining in the overworld to cause evolution this Pokémon species. */
  needs_overworld_rain?: boolean;

  /** The Pokémon species that must be in the players party in order for the evolving Pokémon species to evolve into this Pokémon species. */
  @oneOf party_species: PokemonSpeciesSummary | null;

  /** The player must have a Pokémon of this type in their party during the evolution trigger event in order for the evolving Pokémon species to evolve into this Pokémon species. */
  @oneOf party_type: TypeSummary | null;

  /** The required relation between the Pokémon's Attack and Defense stats. 1 means Attack > Defense. 0 means Attack = Defense. -1 means Attack < Defense. */
  @minValue(-1) @maxValue(1) relative_physical_stats?: integer | null;

  /** The required time of day. Day or night. */
  @maxLength(10) time_of_day?: string;

  /** Pokémon species for which this one must be traded. */
  @oneOf trade_species: PokemonSpeciesSummary | null;

  /** Whether or not the 3DS needs to be turned upside-down as this Pokémon levels up. */
  turn_upside_down?: boolean;

  /** The required region in which this evolution can occur. */
  @oneOf region: RegionSummary | null;

  /** The Pokémon form required before evolving, or null if unrestricted. */
  @oneOf required_pokemon_form: PokemonFormSummary | null;

  /** The Pokémon form produced by this evolution, or null if unspecified. */
  @oneOf evolved_pokemon_form: PokemonFormSummary | null;

  /** The move that must be used by the evolving Pokémon species during the evolution trigger event in order to evolve into this Pokémon species. */
  @oneOf used_move: MoveSummary | null;

  /** The minimum number of times a move must be used in order to evolve into this Pokémon species. */
  @minValue(0) @maxValue(32767) min_move_count?: integer | null;

  /** The minimum number of steps that must be taken in order to evolve into this Pokémon species. */
  @minValue(0) @maxValue(32767) min_steps?: integer | null;

  /** The minimum amount of damage taken during the evolution trigger event in order to evolve into this Pokémon species. */
  @minValue(0) @maxValue(32767) min_damage_taken?: integer | null;

  /** The natures that allow this evolution, or null if unrestricted. */
  @visibility(Lifecycle.Read) allowed_natures: NatureSummary[] | null;

  /** An additional evolution condition expressed in reverse Polish notation, or null if none. */
  @visibility(Lifecycle.Read) @oneOf condition_expression: EvolutionConditionExpression | null;
}

model PokemonFormDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The order in which forms should be sorted within all forms. Multiple forms may have equal order, in which case they should fall back on sorting by name. */
  @minValue(-1) @maxValue(32767) order?: integer | null;

  /** The order in which forms should be sorted within a species' forms. */
  @minValue(0) @maxValue(32767) form_order?: integer | null;

  /** True for exactly one form used as the default for each Pokémon. */
  is_default?: boolean;

  /** Whether or not this form can only happen during battle. */
  is_battle_only?: boolean;

  /** Whether or not this form requires mega evolution. */
  is_mega?: boolean;

  /** The name of this form. */
  @maxLength(30) form_name: string;

  /** The Pokémon that can take on this form. */
  pokemon: PokemonSummary;

  /** A set of sprites used to depict this Pokémon form in the game. */
  @visibility(Lifecycle.Read) sprites: PokemonFormSprites;

  /** The version group this Pokémon form was introduced in. */
  version_group: VersionGroupSummary;

  /** The form specific form name of this Pokémon form, or empty if the form does not have a specific name. */
  @visibility(Lifecycle.Read) form_names: PokemonFormName[];

  /** The form specific full name of this Pokémon form, or empty if the form does not have a specific name. */
  @visibility(Lifecycle.Read) names: PokemonFormName[];

  /** A list of details showing types this Pokémon form has. */
  @visibility(Lifecycle.Read) types: PokemonFormType[];

  /** The conditions that trigger this form. Resource names and URLs are included when the trigger requires a resource. */
  @visibility(Lifecycle.Read) trigger_conditions: PokemonFormTriggerCondition[];

  /** The flavor text of this form listed in different languages and versions. */
  @visibility(Lifecycle.Read) flavor_text_entries: PokemonFormFlavorText[];
}

model PokemonFormFlavorText {
  /** The localized flavor text for an API resource in a specific language. Note that this text is left unprocessed as it is found in game files. This means that it contains special characters that one might want to replace with their visible decodable version. Please check out this <a href='https://github.com/veekun/pokedex/issues/218#issuecomment-339841781' >issue</a> to find out more. */
  flavor_text: string;

  /** The language this name is in. */
  language: LanguageSummary;

  /** The game version this flavor text is extracted from. */
  version: VersionSummary;
}

model PokemonFormName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokemonFormSprites {
  /** The default depiction of this Pokémon from the front in battle. */
  front_default: string | null;

  /** The shiny depiction of this Pokémon from the front in battle. */
  front_shiny: string | null;

  /** The female depiction of this Pokémon from the front in battle. */
  front_female: string | null;

  /** The shiny female depiction of this Pokémon from the front in battle. */
  front_shiny_female: string | null;

  /** The default depiction of this Pokémon from the back in battle. */
  back_default: string | null;

  /** The shiny depiction of this Pokémon from the back in battle. */
  back_shiny: string | null;

  /** The female depiction of this Pokémon from the back in battle. */
  back_female: string | null;

  /** The shiny female depiction of this Pokémon from the back in battle. */
  back_shiny_female: string | null;

  /** Additional sprites grouped by source, such as official artwork, HOME, and Showdown. Available keys vary by resource. */
  other?: PokemonSpritesOther;

  /** Sprites grouped by generation and game. Available keys vary by resource. */
  versions?: Record<Record<unknown>>;
}

model PokemonFormSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokemonFormTriggerCondition {
  /** The trigger for this form change. */
  trigger: string;

  /** The name of the required item, ability, or move. Only present for a resource-based trigger. */
  name?: string;

  /** The URL of the required item, ability, or move. Only present for a resource-based trigger. */
  url?: url;

  /** The required base form. Only present when the trigger specifies one. */
  base_form?: PokemonFormSummary;
}

model PokemonFormType {
  /** The order the Pokémon's types are listed in. */
  @minValue(1) @maxValue(2) slot: integer;

  /** The type the referenced Form has. */
  type: TypeSummary;
}

model PokemonGameIndex {
  /** The internal id of an API resource within game data. */
  @minValue(0) @maxValue(2147483647) game_index: integer;

  /** The version relevent to this game index. */
  version: VersionSummary;
}

model PokemonHabitatDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: PokemonHabitatName[];

  /** A list of the Pokémon species that can be found in this habitat. */
  @visibility(Lifecycle.Read) pokemon_species: PokemonSpeciesSummary[];
}

model PokemonHabitatName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokemonHabitatSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokemonHeldItem {
  /** The Pokémon that holds this item. */
  pokemon: PokemonSummary;

  /** The details for the version that this item is held in by the Pokémon. */
  version_details: PokemonHeldItemVersion[];
}

model PokemonHeldItemSummary {
  /** The item the referenced Pokémon holds. */
  item: ItemSummary;

  /** The details of the different versions in which the item is held. */
  version_details: PokemonHeldItemVersion[];
}

model PokemonHeldItemVersion {
  /** How often the item is held. */
  rarity: integer;

  /** The version in which the item is held. */
  version: VersionSummary;
}

model PokemonMove {
  /** The move the Pokémon can learn. */
  move: MoveSummary;

  /** The details of the version in which the Pokémon can learn the move. */
  version_group_details: PokemonMoveVersionGroup[];
}

model PokemonMoveVersionGroup {
  /** The minimum level to learn the move. */
  level_learned_at: integer;

  /** The method by which the move is learned. */
  move_learn_method: MoveLearnMethodSummary;

  /** The version group in which the move is learned. */
  version_group: VersionGroupSummary;

  /** Order by which the pokemon will learn the move. A newly learnt move will replace the move with lowest order. */
  order?: integer | null;

  /** The level at which move styles unlock in Pokémon Legends: Arceus or Plus Moves unlock in Pokémon Legends: Z-A. Null when no natural unlock level is recorded. */
  enhancement_level?: integer | null;
}

model PokemonPastAbility {
  /** The abilities the referenced pokémon had up to and including the listed generation. If null, the slot was previously empty. */
  abilities: PokemonAbilityPast[];

  /** The last generation in which the referenced pokémon had the listed abilities. */
  generation: GenerationSummary;
}

model PokemonPastStat {
  /** The last generation in which the referenced pokémon had the listed stats. */
  generation: GenerationSummary;

  /** The stat the Pokémon had up to and including the listed generation. */
  stats: PokemonStat[];
}

model PokemonPastType {
  /** The last generation in which the referenced pokémon had the listed types. */
  generation: GenerationSummary;

  /** The types the referenced pokémon had up to and including the listed generation. */
  types: PokemonType[];
}

model PokemonShapeAwesomeName {
  /** The localized "scientific" name for an API resource in a specific language. */
  @maxLength(30) awesome_name: string;

  /** The language this "scientific" name is in. */
  language: LanguageSummary;
}

model PokemonShapeDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The "scientific" name of this Pokémon shape listed in different languages. */
  @visibility(Lifecycle.Read) awesome_names: PokemonShapeAwesomeName[];

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: PokemonShapeName[];

  /** A list of the Pokémon species that have this shape. */
  @visibility(Lifecycle.Read) pokemon_species: PokemonSpeciesSummary[];
}

model PokemonShapeName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokemonShapeSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokemonSpeciesDescription {
  /** The localized description for an API resource in a specific language. */
  @maxLength(2000) description?: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokemonSpeciesDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The order in which species should be sorted. Based on National Dex order, except families are grouped together and sorted by stage. */
  @minValue(-1) @maxValue(32767) order?: integer | null;

  /** The chance of this Pokémon being female, in eighths; or -1 for genderless. */
  @minValue(-1) @maxValue(8) gender_rate?: integer | null;

  /** The base capture rate; up to 255. The higher the number, the easier the catch. */
  @minValue(0) @maxValue(255) capture_rate?: integer | null;

  /** The happiness when caught by a normal Pokéball; up to 255. The higher the number, the happier the Pokémon. */
  @minValue(0) @maxValue(255) base_happiness?: integer | null;

  /** Whether or not this is a baby Pokémon. */
  is_baby?: boolean;

  /** Whether or not this is a legendary Pokémon. */
  is_legendary?: boolean;

  /** Whether or not this is a mythical Pokémon. */
  is_mythical?: boolean;

  /** Initial hatch counter: one must walk Y × (hatch_counter + 1) steps before this Pokémon's egg hatches, unless utilizing bonuses like Flame Body's. Y varies per generation. In Generations II, III, and VII, Egg cycles are 256 steps long. In Generation IV, Egg cycles are 255 steps long. In Pokémon Brilliant Diamond and Shining Pearl, Egg cycles are also 255 steps long, but are shorter on special dates. In Generations V and VI, Egg cycles are 257 steps long. In Pokémon Sword and Shield, and in Pokémon Scarlet and Violet, Egg cycles are 128 steps long. */
  @minValue(0) @maxValue(255) hatch_counter?: integer | null;

  /** Whether or not this Pokémon has visual gender differences. */
  has_gender_differences?: boolean;

  /** Whether or not this Pokémon has multiple forms and can switch between them. */
  forms_switchable?: boolean;

  /** The rate at which this Pokémon species gains levels. */
  growth_rate: GrowthRateSummary;

  /** A list of Pokedexes and the indexes reserved within them for this Pokémon species. */
  @visibility(Lifecycle.Read) pokedex_numbers: PokemonDexEntry[];

  /** A list of egg groups this Pokémon species is a member of. */
  @visibility(Lifecycle.Read) egg_groups: EggGroupSummary[];

  /** The color of this Pokémon for Pokédex search. */
  color: PokemonColorSummary;

  /** The shape of this Pokémon for Pokédex search. */
  shape: PokemonShapeSummary;

  /** The Pokémon species that evolves into this Pokemon_species. */
  @oneOf evolves_from_species: PokemonSpeciesSummary | null;

  /** The evolution chain this Pokémon species is a member of. */
  evolution_chain: EvolutionChainSummary;

  /** The habitat this Pokémon species can be encountered in. */
  @oneOf habitat: PokemonHabitatSummary | null;

  /** The generation this Pokémon species was introduced in. */
  generation: GenerationSummary;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: PokemonSpeciesName[];

  /** A list of encounters that can be had with this Pokémon species in pal park. */
  @visibility(Lifecycle.Read) pal_park_encounters: PokemonSpeciesPalParkEncounter[];

  /** Descriptions of different forms Pokémon take on within the Pokémon species. */
  @visibility(Lifecycle.Read) form_descriptions: PokemonSpeciesDescription[];

  /** A list of flavor text entries for this Pokémon species. */
  @visibility(Lifecycle.Read) flavor_text_entries: PokemonSpeciesFlavorText[];

  /** The genus of this Pokémon species listed in multiple languages. */
  @visibility(Lifecycle.Read) genera: PokemonSpeciesGenus[];

  /** A list of the Pokémon that exist within this Pokémon species. */
  @visibility(Lifecycle.Read) varieties: PokemonSpeciesVariety[];
}

model PokemonSpeciesFlavorText {
  /** The localized flavor text for an API resource in a specific language. Note that this text is left unprocessed as it is found in game files. This means that it contains special characters that one might want to replace with their visible decodable version. Please check out this <a href='https://github.com/veekun/pokedex/issues/218#issuecomment-339841781' >issue</a> to find out more. */
  flavor_text: string;

  /** The language this name is in. */
  language: LanguageSummary;

  /** The game version this flavor text is extracted from. */
  version: VersionSummary;
}

model PokemonSpeciesGenus {
  /** The localized genus for the referenced Pokémon species */
  @maxLength(30) genus: string;

  /** The language this genus is in. */
  language: LanguageSummary;
}

model PokemonSpeciesName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model PokemonSpeciesPalParkEncounter {
  /** The base score given to the player when the referenced Pokémon is caught during a pal park run. */
  @minValue(0) @maxValue(32767) base_score?: integer | null;

  /** The base rate for encountering the referenced Pokémon in this pal park area. */
  @minValue(0) @maxValue(32767) rate: integer;

  /** The pal park area where this encounter happens. */
  area: PalParkAreaSummary;
}

model PokemonSpeciesSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokemonSpeciesVariety {
  /** Whether this variety is the default variety. */
  is_default: boolean;

  /** The Pokémon variety. */
  pokemon: PokemonSummary;
}

model PokemonSprites {
  /** The default depiction of this Pokémon from the front in battle. */
  front_default: string | null;

  /** The shiny depiction of this Pokémon from the front in battle. */
  front_shiny: string | null;

  /** The female depiction of this Pokémon from the front in battle. */
  front_female: string | null;

  /** The shiny female depiction of this Pokémon from the front in battle. */
  front_shiny_female: string | null;

  /** The default depiction of this Pokémon from the back in battle. */
  back_default: string | null;

  /** The shiny depiction of this Pokémon from the back in battle. */
  back_shiny: string | null;

  /** The female depiction of this Pokémon from the back in battle. */
  back_female: string | null;

  /** The shiny female depiction of this Pokémon from the back in battle. */
  back_shiny_female: string | null;

  /** Additional sprites grouped by source, such as official artwork, HOME, and Showdown. Available keys vary by resource. */
  other?: PokemonSpritesOther;

  /** Sprites grouped by generation and game. Available keys vary by resource. */
  versions?: Record<Record<unknown>>;
}

model PokemonSpritesOther {
  /** Pokémon Dream World artwork URLs. */
  dream_world?: PokemonSpritesOtherDreamWorld;

  /** Pokémon HOME sprite URLs. */
  home?: PokemonSpritesOtherHome;

  /** Pokémon Showdown sprite URLs. */
  showdown?: PokemonSpritesOtherShowdown;

  /** Official Pokémon artwork URLs, including shiny artwork and version-specific variants. */
  `official-artwork`?: PokemonSpritesOtherOfficialArtwork;
}

model PokemonSpritesOtherDreamWorld {
  /** The URL of the default Pokémon Dream World front image, or null if unavailable. */
  front_default: string | null;

  /** The URL of the female Pokémon Dream World front image, or null if unavailable. */
  front_female: string | null;
}

model PokemonSpritesOtherHome {
  /** The URL of the default Pokémon HOME front image, or null if unavailable. */
  front_default: string | null;

  /** The URL of the female Pokémon HOME front image, or null if unavailable. */
  front_female: string | null;

  /** The URL of the shiny Pokémon HOME front image, or null if unavailable. */
  front_shiny: string | null;

  /** The URL of the shiny female Pokémon HOME front image, or null if unavailable. */
  front_shiny_female: string | null;
}

model PokemonSpritesOtherOfficialArtwork {
  /** The URL of the default front official artwork, or null if unavailable. */
  front_default: string | null;

  /** The URL of the shiny front official artwork, or null if unavailable. */
  front_shiny: string | null;

  /** Additional official artwork grouped by version. Available keys vary by resource. */
  versions?: Record<Record<unknown>>;
}

model PokemonSpritesOtherShowdown {
  /** The URL of the default Pokémon Showdown front image, or null if unavailable. */
  front_default: string | null;

  /** The URL of the female Pokémon Showdown front image, or null if unavailable. */
  front_female: string | null;

  /** The URL of the shiny Pokémon Showdown front image, or null if unavailable. */
  front_shiny: string | null;

  /** The URL of the shiny female Pokémon Showdown front image, or null if unavailable. */
  front_shiny_female: string | null;

  /** The URL of the default Pokémon Showdown back image, or null if unavailable. */
  back_default: string | null;

  /** The URL of the female Pokémon Showdown back image, or null if unavailable. */
  back_female: string | null;

  /** The URL of the shiny Pokémon Showdown back image, or null if unavailable. */
  back_shiny: string | null;

  /** The URL of the shiny female Pokémon Showdown back image, or null if unavailable. */
  back_shiny_female: string | null;
}

model PokemonStat {
  /** The base value of the stat. */
  @minValue(1) @maxValue(255) base_stat: integer;

  /** The effort points (EV) the Pokémon has in the stat. */
  @minValue(0) @maxValue(255) effort: integer;

  /** The stat the Pokémon has. */
  stat: StatSummary;
}

model PokemonSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model PokemonType {
  /** The order the Pokémon's types are listed in. */
  @minValue(1) @maxValue(2) slot: integer;

  /** The type the referenced Pokémon has. */
  type: TypeSummary;
}

model RegionDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A list of locations that can be found in this region. */
  @visibility(Lifecycle.Read) locations: LocationSummary[];

  /** The generation this region was introduced in. */
  @visibility(Lifecycle.Read) @oneOf main_generation: GenerationSummary | null;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: RegionName[];

  /** A list of pokédexes that catalogue Pokémon in this region. */
  @visibility(Lifecycle.Read) pokedexes: PokedexSummary[];

  /** A list of version groups where this region can be visited. */
  @visibility(Lifecycle.Read) version_groups: VersionGroupSummary[];
}

model RegionName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model RegionSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model StatAffectingMoves {
  /** A list of moves and how they change the referenced stat. */
  increase: MoveStatChange[];

  /** A list of moves and how they change the referenced stat. */
  decrease: MoveStatChange[];
}

model StatAffectingNatures {
  /** A list of natures and how they change the referenced stat. */
  increase: NatureSummary[];

  /** A list of nature sand how they change the referenced stat. */
  decrease: NatureSummary[];
}

model StatDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** ID the games use for this stat. */
  @minValue(0) @maxValue(32767) game_index: integer;

  /** Whether this stat only exists within a battle. */
  is_battle_only?: boolean;

  /** A detail of moves which affect this stat positively or negatively. */
  @visibility(Lifecycle.Read) affecting_moves: StatAffectingMoves;

  /** A detail of natures which affect this stat positively or negatively. */
  @visibility(Lifecycle.Read) affecting_natures: StatAffectingNatures;

  /** Items that affect this stat, such as vitamins and battle items. */
  @visibility(Lifecycle.Read) affecting_items: ItemSummary[];

  /** A list of characteristics that are set on a Pokémon when its highest base stat is this stat. */
  @visibility(Lifecycle.Read) characteristics: CharacteristicSummary[];

  /** The class of damage this stat is directly related to. */
  @oneOf move_damage_class: MoveDamageClassSummary | null;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: StatName[];
}

model StatName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model StatSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model SuperContestEffectDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The level of appeal this super contest effect has. */
  @minValue(0) @maxValue(32767) appeal: integer;

  /** The flavor text of this super contest effect listed in different languages. */
  @visibility(Lifecycle.Read) flavor_text_entries: SuperContestEffectFlavorText[];

  /** A list of moves that have the effect when used in super contests. */
  @visibility(Lifecycle.Read) moves: MoveSummary[];
}

model SuperContestEffectFlavorText {
  /** The localized flavor text for an API resource in a specific language. */
  @maxLength(500) flavor_text: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model SuperContestEffectSummary {
  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

/** Serializer for the Type resource */
model TypeDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** A detail of how effective this type is toward others and vice versa. */
  @visibility(Lifecycle.Read) damage_relations: TypeRelationships;

  /** A list of details of how effective this type was toward others and vice versa in previous generations */
  @visibility(Lifecycle.Read) past_damage_relations: TypePastRelationships[];

  /** A list of game indices relevent to this item by generation. */
  @visibility(Lifecycle.Read) game_indices: TypeGameIndex[];

  /** The generation this type was introduced in. */
  generation: GenerationSummary;

  /** The class of damage inflicted by this type. */
  @oneOf move_damage_class: MoveDamageClassSummary | null;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: TypeName[];

  /** A list of details of Pokémon that have this type. */
  @visibility(Lifecycle.Read) pokemon: TypePokemon[];

  /** A list of moves that have this type. */
  @visibility(Lifecycle.Read) moves: MoveSummary[];

  /** Type icons grouped by generation and game, with name_icon and symbol_icon URLs. Unavailable icons are null. */
  @visibility(Lifecycle.Read) sprites: Record<Record<TypeGameSprite>>;
}

model TypeGameIndex {
  /** The internal id of an API resource within game data. */
  @minValue(0) @maxValue(2147483647) game_index: integer;

  /** The generation relevent to this game index. */
  generation: GenerationSummary;
}

model TypeGameSprite {
  /** The URL of the icon displaying the type name in this game, or null if unavailable. */
  name_icon?: string | null;

  /** The URL of the type symbol icon in this game, or null if unavailable. */
  symbol_icon?: string | null;
}

model TypeName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model TypePastRelationships {
  /** The last generation in which the referenced type had the listed damage relations */
  generation: GenerationSummary;

  /** The damage relations the referenced type had up to and including the listed generation */
  damage_relations: TypeRelationships;
}

model TypePokemon {
  /** The order the Pokémon's types are listed in. */
  @minValue(1) @maxValue(2) slot: integer;

  /** The Pokémon that has the referenced type. */
  pokemon: PokemonSummary;
}

model TypeRelationships {
  /** A list of types this type has no effect on. */
  no_damage_to: TypeSummary[];

  /** A list of types this type is not very effect against. */
  half_damage_to: TypeSummary[];

  /** A list of types this type is very effect against. */
  double_damage_to: TypeSummary[];

  /** A list of types that have no effect on this type. */
  no_damage_from: TypeSummary[];

  /** A list of types that are not very effective against this type. */
  half_damage_from: TypeSummary[];

  /** A list of types that are very effective against this type. */
  double_damage_from: TypeSummary[];
}

model TypeSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

/**
 * Should have a link to Version Group info but the Circular
 * dependency and compilation order fight eachother and I'm
 * not sure how to add anything other than a hyperlink
 */
model VersionDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** The name of this resource listed in different languages. */
  @visibility(Lifecycle.Read) names: VersionName[];

  /** The version group this version belongs to. */
  version_group: VersionGroupSummary;
}

model VersionGroupDetail {
  /** The identifier for this resource. */
  @visibility(Lifecycle.Read) id: integer;

  /** The name for this resource. */
  @maxLength(200) name: string;

  /** Order for sorting. Almost by date of release, except similar versions are grouped together. */
  @minValue(-1) @maxValue(32767) order?: integer | null;

  /** The generation this version was introduced in. */
  generation: GenerationSummary;

  /** A list of methods in which Pokémon can learn moves in this version group. */
  @visibility(Lifecycle.Read) move_learn_methods: MoveLearnMethodSummary[];

  /** A list of Pokédexes introduces in this version group. */
  @visibility(Lifecycle.Read) pokedexes: PokedexSummary[];

  /** A list of regions that can be visited in this version group. */
  @visibility(Lifecycle.Read) regions: RegionSummary[];

  /** The versions this version group owns. */
  @visibility(Lifecycle.Read) versions: VersionSummary[];
}

model VersionGroupSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

model VersionName {
  /** The localized name for an API resource in a specific language. */
  @maxLength(200) name: string;

  /** The language this name is in. */
  language: LanguageSummary;
}

model VersionSummary {
  /** The name of the referenced resource. */
  @maxLength(200) name: string;

  /** The URL of the referenced resource. */
  @visibility(Lifecycle.Read) url: url;
}

/** Returns metadata about the current deployed version of the API, including the git commit hash, deploy date, and tag (if any). */
@tag("utility")
@route("/api/v2/meta/")
@get
@summary("Get API metadata")
op meta_retrieve(): PokeapiMetaResponse;

/** Abilities provide passive effects for Pokémon in battle or in the overworld. Pokémon have multiple possible abilities but can have only one ability at a time. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Ability) for greater detail. */
@tag("pokemon")
@route("/api/v2/ability/")
@get
@summary("List abilities")
op ability_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedAbilitySummaryList;

/** Abilities provide passive effects for Pokémon in battle or in the overworld. Pokémon have multiple possible abilities but can have only one ability at a time. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Ability) for greater detail. */
@tag("pokemon")
@route("/api/v2/ability/{id}/")
@get
@summary("Get ability")
op ability_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): AbilityDetail;

/** Berries are small fruits that can provide HP and status condition restoration, stat enhancement, and even damage negation when eaten by Pokémon. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Berry) for greater detail. */
@tag("berries")
@route("/api/v2/berry/")
@get
@summary("List berries")
op berry_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedBerrySummaryList;

/** Berries are small fruits that can provide HP and status condition restoration, stat enhancement, and even damage negation when eaten by Pokémon. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Berry) for greater detail. */
@tag("berries")
@route("/api/v2/berry/{id}/")
@get
@summary("Get a berry")
op berry_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): BerryDetail;

/** Berries can be soft or hard. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Category:Berries_by_firmness) for greater detail. */
@tag("berries")
@route("/api/v2/berry-firmness/")
@get
@summary("List berry firmness")
op berry_firmness_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedBerryFirmnessSummaryList;

/** Berries can be soft or hard. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Category:Berries_by_firmness) for greater detail. */
@tag("berries")
@route("/api/v2/berry-firmness/{id}/")
@get
@summary("Get berry by firmness")
op berry_firmness_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): BerryFirmnessDetail;

/** Flavors determine whether a Pokémon will benefit or suffer from eating a berry based on their **nature**. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Flavor) for greater detail. */
@tag("berries")
@route("/api/v2/berry-flavor/")
@get
@summary("List berry flavors")
op berry_flavor_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedBerryFlavorSummaryList;

/** Flavors determine whether a Pokémon will benefit or suffer from eating a berry based on their **nature**. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Flavor) for greater detail. */
@tag("berries")
@route("/api/v2/berry-flavor/{id}/")
@get
@summary("Get berries by flavor")
op berry_flavor_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): BerryFlavorDetail;

/** Characteristics indicate which stat contains a Pokémon's highest IV. A Pokémon's Characteristic is determined by the remainder of its highest IV divided by 5 (gene_modulo). Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Characteristic) for greater detail. */
@tag("pokemon")
@route("/api/v2/characteristic/")
@get
@summary("List characteristics")
op characteristic_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,
): PaginatedCharacteristicSummaryList;

/** Characteristics indicate which stat contains a Pokémon's highest IV. A Pokémon's Characteristic is determined by the remainder of its highest IV divided by 5 (gene_modulo). Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Characteristic) for greater detail. */
@tag("pokemon")
@route("/api/v2/characteristic/{id}/")
@get
@summary("Get characteristic")
op characteristic_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): CharacteristicDetail;

/** Contest types are categories judges used to weigh a Pokémon's condition in Pokémon contests. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Contest_condition) for greater detail. */
@tag("contests")
@route("/api/v2/contest-type/")
@get
@summary("List contest types")
op contest_type_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedContestTypeSummaryList;

/** Contest types are categories judges used to weigh a Pokémon's condition in Pokémon contests. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Contest_condition) for greater detail. */
@tag("contests")
@route("/api/v2/contest-type/{id}/")
@get
@summary("Get contest type")
op contest_type_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): ContestTypeDetail;

/** Contest effects refer to the effects of moves when used in contests. */
@tag("contests")
@route("/api/v2/contest-effect/")
@get
@summary("List contest effects")
op contest_effect_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,
): PaginatedContestEffectSummaryList;

/** Contest effects refer to the effects of moves when used in contests. */
@tag("contests")
@route("/api/v2/contest-effect/{id}/")
@get
@summary("Get contest effect")
op contest_effect_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): ContestEffectDetail;

/** Egg Groups are categories which determine which Pokémon are able to interbreed. Pokémon may belong to either one or two Egg Groups. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Egg_Group) for greater detail. */
@tag("pokemon")
@route("/api/v2/egg-group/")
@get
@summary("List egg groups")
op egg_group_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedEggGroupSummaryList;

/** Egg Groups are categories which determine which Pokémon are able to interbreed. Pokémon may belong to either one or two Egg Groups. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Egg_Group) for greater detail. */
@tag("pokemon")
@route("/api/v2/egg-group/{id}/")
@get
@summary("Get egg group")
op egg_group_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): EggGroupDetail;

/** Methods by which the player might can encounter Pokémon in the wild, e.g., walking in tall grass. Check out Bulbapedia for greater detail. */
@tag("encounters")
@route("/api/v2/encounter-method/")
@get
@summary("List encounter methods")
op encounter_method_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedEncounterMethodSummaryList;

/** Methods by which the player might can encounter Pokémon in the wild, e.g., walking in tall grass. Check out Bulbapedia for greater detail. */
@tag("encounters")
@route("/api/v2/encounter-method/{id}/")
@get
@summary("Get encounter method")
op encounter_method_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): EncounterMethodDetail;

/** Conditions which affect what pokemon might appear in the wild, e.g., day or night. */
@tag("encounters")
@route("/api/v2/encounter-condition/")
@get
@summary("List encounter conditions")
op encounter_condition_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedEncounterConditionSummaryList;

/** Conditions which affect what pokemon might appear in the wild, e.g., day or night. */
@tag("encounters")
@route("/api/v2/encounter-condition/{id}/")
@get
@summary("Get encounter condition")
op encounter_condition_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): EncounterConditionDetail;

/** Encounter condition values are the various states that an encounter condition can have, i.e., time of day can be either day or night. */
@tag("encounters")
@route("/api/v2/encounter-condition-value/")
@get
@summary("List encounter condition values")
op encounter_condition_value_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedEncounterConditionValueSummaryList;

/** Encounter condition values are the various states that an encounter condition can have, i.e., time of day can be either day or night. */
@tag("encounters")
@route("/api/v2/encounter-condition-value/{id}/")
@get
@summary("Get encounter condition value")
op encounter_condition_value_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): EncounterConditionValueDetail;

/** Evolution chains are essentially family trees. They start with the lowest stage within a family and detail evolution conditions for each as well as Pokémon they can evolve into up through the hierarchy. */
@tag("evolution")
@route("/api/v2/evolution-chain/")
@get
@summary("List evolution chains")
op evolution_chain_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,
): PaginatedEvolutionChainSummaryList;

/** Evolution chains are essentially family trees. They start with the lowest stage within a family and detail evolution conditions for each as well as Pokémon they can evolve into up through the hierarchy. */
@tag("evolution")
@route("/api/v2/evolution-chain/{id}/")
@get
@summary("Get evolution chain")
op evolution_chain_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): EvolutionChainDetail;

/** Evolution triggers are the events and conditions that cause a Pokémon to evolve. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Methods_of_evolution) for greater detail. */
@tag("evolution")
@route("/api/v2/evolution-trigger/")
@get
@summary("List evolution triggers")
op evolution_trigger_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedEvolutionTriggerSummaryList;

/** Evolution triggers are the events and conditions that cause a Pokémon to evolve. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Methods_of_evolution) for greater detail. */
@tag("evolution")
@route("/api/v2/evolution-trigger/{id}/")
@get
@summary("Get evolution trigger")
op evolution_trigger_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): EvolutionTriggerDetail;

/** Evolution variables represent parameters (such as Encryption Constant and Personality Value) used in boolean expressions for form-branching evolutions. Check out [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/Personality_value) for greater detail. */
@tag("evolution")
@route("/api/v2/evolution-variable/")
@get
@summary("List evolution variables")
op evolution_variable_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedEvolutionVariableSummaryList;

/** Evolution variables represent parameters (such as Encryption Constant and Personality Value) used in boolean expressions for form-branching evolutions. Check out [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/Personality_value) for greater detail. */
@tag("evolution")
@route("/api/v2/evolution-variable/{id}/")
@get
@summary("Get evolution variable")
op evolution_variable_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): EvolutionVariableDetail;

/** A generation is a grouping of the Pokémon games that separates them based on the Pokémon they include. In each generation, a new set of Pokémon, Moves, Abilities and Types that did not exist in the previous generation are released. */
@tag("games")
@route("/api/v2/generation/")
@get
@summary("List genrations")
op generation_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedGenerationSummaryList;

/** A generation is a grouping of the Pokémon games that separates them based on the Pokémon they include. In each generation, a new set of Pokémon, Moves, Abilities and Types that did not exist in the previous generation are released. */
@tag("games")
@route("/api/v2/generation/{id}/")
@get
@summary("Get genration")
op generation_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): GenerationDetail;

/** Genders were introduced in Generation II for the purposes of breeding Pokémon but can also result in visual differences or even different evolutionary lines. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Gender) for greater detail. */
@tag("pokemon")
@route("/api/v2/gender/")
@get
@summary("List genders")
op gender_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedGenderSummaryList;

/** Genders were introduced in Generation II for the purposes of breeding Pokémon but can also result in visual differences or even different evolutionary lines. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Gender) for greater detail. */
@tag("pokemon")
@route("/api/v2/gender/{id}/")
@get
@summary("Get gender")
op gender_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): GenderDetail;

/** Growth rates are the speed with which Pokémon gain levels through experience. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Experience) for greater detail. */
@tag("pokemon")
@route("/api/v2/growth-rate/")
@get
@summary("List growth rates")
op growth_rate_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedGrowthRateSummaryList;

/** Growth rates are the speed with which Pokémon gain levels through experience. Check out [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Experience) for greater detail. */
@tag("pokemon")
@route("/api/v2/growth-rate/{id}/")
@get
@summary("Get growth rate")
op growth_rate_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): GrowthRateDetail;

/** An item is an object in the games which the player can pick up, keep in their bag, and use in some manner. They have various uses, including healing, powering up, helping catch Pokémon, or to access a new area. */
@tag("items")
@route("/api/v2/item/")
@get
@summary("List items")
op item_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedItemSummaryList;

/** An item is an object in the games which the player can pick up, keep in their bag, and use in some manner. They have various uses, including healing, powering up, helping catch Pokémon, or to access a new area. */
@tag("items")
@route("/api/v2/item/{id}/")
@get
@summary("Get item")
op item_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): ItemDetail;

/** Item categories determine where items will be placed in the players bag. */
@tag("items")
@route("/api/v2/item-category/")
@get
@summary("List item categories")
op item_category_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedItemCategorySummaryList;

/** Item categories determine where items will be placed in the players bag. */
@tag("items")
@route("/api/v2/item-category/{id}/")
@get
@summary("Get item category")
op item_category_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): ItemCategoryDetail;

/** Item attributes define particular aspects of items, e.g."usable in battle" or "consumable". */
@tag("items")
@route("/api/v2/item-attribute/")
@get
@summary("List item attributes")
op item_attribute_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedItemAttributeSummaryList;

/** Item attributes define particular aspects of items, e.g."usable in battle" or "consumable". */
@tag("items")
@route("/api/v2/item-attribute/{id}/")
@get
@summary("Get item attribute")
op item_attribute_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): ItemAttributeDetail;

/** The various effects of the move"Fling" when used with different items. */
@tag("items")
@route("/api/v2/item-fling-effect/")
@get
@summary("List item fling effects")
op item_fling_effect_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedItemFlingEffectSummaryList;

/** The various effects of the move"Fling" when used with different items. */
@tag("items")
@route("/api/v2/item-fling-effect/{id}/")
@get
@summary("Get item fling effect")
op item_fling_effect_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): ItemFlingEffectDetail;

/** Pockets within the players bag used for storing items by category. */
@tag("items")
@route("/api/v2/item-pocket/")
@get
@summary("List item pockets")
op item_pocket_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedItemPocketSummaryList;

/** Pockets within the players bag used for storing items by category. */
@tag("items")
@route("/api/v2/item-pocket/{id}/")
@get
@summary("Get item pocket")
op item_pocket_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): ItemPocketDetail;

/** Currencies used to buy items. */
@tag("items")
@route("/api/v2/currency/")
@get
@summary("List currencies")
op currency_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedCurrencySummaryList;

/** Currencies used to buy items. */
@tag("items")
@route("/api/v2/currency/{id}/")
@get
@summary("Get currency")
op currency_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): CurrencyDetail;

/** Languages for translations of API resource information. */
@tag("utility")
@route("/api/v2/language/")
@get
@summary("List languages")
op language_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedLanguageSummaryList;

/** Languages for translations of API resource information. */
@tag("utility")
@route("/api/v2/language/{id}/")
@get
@summary("Get language")
op language_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): LanguageDetail;

/** Locations that can be visited within the games. Locations make up sizable portions of regions, like cities or routes. */
@tag("location")
@route("/api/v2/location/")
@get
@summary("List locations")
op location_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedLocationSummaryList;

/** Locations that can be visited within the games. Locations make up sizable portions of regions, like cities or routes. */
@tag("location")
@route("/api/v2/location/{id}/")
@get
@summary("Get location")
op location_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): LocationDetail;

/** Location areas are sections of areas, such as floors in a building or cave. Each area has its own set of possible Pokémon encounters. */
@tag("location")
@route("/api/v2/location-area/")
@get
@summary("List location areas")
op location_area_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,
): PaginatedLocationAreaSummaryList;

/** Location areas are sections of areas, such as floors in a building or cave. Each area has its own set of possible Pokémon encounters. */
@tag("location")
@route("/api/v2/location-area/{id}/")
@get
@summary("Get location area")
op location_area_retrieve(
  /** A unique integer value identifying this location area. */
  @path id: integer,
): LocationAreaDetail;

/** Machines are the representation of items that teach moves to Pokémon. They vary from version to version, so it is not certain that one specific TM or HM corresponds to a single Machine. */
@tag("machines")
@route("/api/v2/machine/")
@get
@summary("List machines")
op machine_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,
): PaginatedMachineSummaryList;

/** Machines are the representation of items that teach moves to Pokémon. They vary from version to version, so it is not certain that one specific TM or HM corresponds to a single Machine. */
@tag("machines")
@route("/api/v2/machine/{id}/")
@get
@summary("Get machine")
op machine_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MachineDetail;

/** Moves are the skills of Pokémon in battle. In battle, a Pokémon uses one move each turn. Some moves (including those learned by Hidden Machine) can be used outside of battle as well, usually for the purpose of removing obstacles or exploring new areas. */
@tag("moves")
@route("/api/v2/move/")
@get
@summary("List moves")
op move_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedMoveSummaryList;

/** Moves are the skills of Pokémon in battle. In battle, a Pokémon uses one move each turn. Some moves (including those learned by Hidden Machine) can be used outside of battle as well, usually for the purpose of removing obstacles or exploring new areas. */
@tag("moves")
@route("/api/v2/move/{id}/")
@get
@summary("Get move")
op move_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MoveDetail;

/** Move Ailments are status conditions caused by moves used during battle. See [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/Status_condition) for greater detail. */
@tag("moves")
@route("/api/v2/move-ailment/")
@get
@summary("List move meta ailments")
op move_ailment_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedMoveMetaAilmentSummaryList;

/** Move Ailments are status conditions caused by moves used during battle. See [Bulbapedia](https://bulbapedia.bulbagarden.net/wiki/Status_condition) for greater detail. */
@tag("moves")
@route("/api/v2/move-ailment/{id}/")
@get
@summary("Get move meta ailment")
op move_ailment_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MoveMetaAilmentDetail;

/** Styles of moves when used in the Battle Palace. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Battle_Frontier_(Generation_III)) for greater detail. */
@tag("moves")
@route("/api/v2/move-battle-style/")
@get
@summary("List move battle styles")
op move_battle_style_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedMoveBattleStyleSummaryList;

/** Styles of moves when used in the Battle Palace. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Battle_Frontier_(Generation_III)) for greater detail. */
@tag("moves")
@route("/api/v2/move-battle-style/{id}/")
@get
@summary("Get move battle style")
op move_battle_style_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MoveBattleStyleDetail;

/** Very general categories that loosely group move effects. */
@tag("moves")
@route("/api/v2/move-category/")
@get
@summary("List move meta categories")
op move_category_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedMoveMetaCategorySummaryList;

/** Very general categories that loosely group move effects. */
@tag("moves")
@route("/api/v2/move-category/{id}/")
@get
@summary("Get move meta category")
op move_category_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MoveMetaCategoryDetail;

/** Damage classes moves can have, e.g. physical, special, or non-damaging. */
@tag("pokemon")
@route("/api/v2/move-damage-class/")
@get
@summary("List move damage classes")
op move_damage_class_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedMoveDamageClassSummaryList;

/** Damage classes moves can have, e.g. physical, special, or non-damaging. */
@tag("pokemon")
@route("/api/v2/move-damage-class/{id}/")
@get
@summary("Get move damage class")
op move_damage_class_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MoveDamageClassDetail;

/** Methods by which Pokémon can learn moves. */
@tag("moves")
@route("/api/v2/move-learn-method/")
@get
@summary("List move learn methods")
op move_learn_method_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedMoveLearnMethodSummaryList;

/** Methods by which Pokémon can learn moves. */
@tag("moves")
@route("/api/v2/move-learn-method/{id}/")
@get
@summary("Get move learn method")
op move_learn_method_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MoveLearnMethodDetail;

/** Targets moves can be directed at during battle. Targets can be Pokémon, environments or even other moves. */
@tag("moves")
@route("/api/v2/move-target/")
@get
@summary("List move targets")
op move_target_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedMoveTargetSummaryList;

/** Targets moves can be directed at during battle. Targets can be Pokémon, environments or even other moves. */
@tag("moves")
@route("/api/v2/move-target/{id}/")
@get
@summary("Get move target")
op move_target_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): MoveTargetDetail;

/** Natures influence how a Pokémon's stats grow. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Nature) for greater detail. */
@tag("pokemon")
@route("/api/v2/nature/")
@get
@summary("List natures")
op nature_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedNatureSummaryList;

/** Natures influence how a Pokémon's stats grow. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Nature) for greater detail. */
@tag("pokemon")
@route("/api/v2/nature/{id}/")
@get
@summary("Get nature")
op nature_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): NatureDetail;

/** Areas used for grouping Pokémon encounters in Pal Park. They're like habitats that are specific to Pal Park. */
@tag("location")
@route("/api/v2/pal-park-area/")
@get
@summary("List pal park areas")
op pal_park_area_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPalParkAreaSummaryList;

/** Areas used for grouping Pokémon encounters in Pal Park. They're like habitats that are specific to Pal Park. */
@tag("location")
@route("/api/v2/pal-park-area/{id}/")
@get
@summary("Get pal park area")
op pal_park_area_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PalParkAreaDetail;

/** A Pokédex is a handheld electronic encyclopedia device; one which is capable of recording and retaining information of the various Pokémon in a given region with the exception of the national dex and some smaller dexes related to portions of a region. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Pokedex) for greater detail. */
@tag("games")
@route("/api/v2/pokedex/")
@get
@summary("List pokedex")
op pokedex_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokedexSummaryList;

/** A Pokédex is a handheld electronic encyclopedia device; one which is capable of recording and retaining information of the various Pokémon in a given region with the exception of the national dex and some smaller dexes related to portions of a region. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Pokedex) for greater detail. */
@tag("games")
@route("/api/v2/pokedex/{id}/")
@get
@summary("Get pokedex")
op pokedex_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokedexDetail;

/** Pokémon are the creatures that inhabit the world of the Pokémon games. They can be caught using Pokéballs and trained by battling with other Pokémon. Each Pokémon belongs to a specific species but may take on a variant which makes it differ from other Pokémon of the same species, such as base stats, available abilities and typings. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9mon_(species)) for greater detail. */
@tag("pokemon")
@route("/api/v2/pokemon/")
@get
@summary("List pokemon")
op pokemon_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokemonSummaryList;

/** Pokémon are the creatures that inhabit the world of the Pokémon games. They can be caught using Pokéballs and trained by battling with other Pokémon. Each Pokémon belongs to a specific species but may take on a variant which makes it differ from other Pokémon of the same species, such as base stats, available abilities and typings. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9mon_(species)) for greater detail. */
@tag("pokemon")
@route("/api/v2/pokemon/{id}/")
@get
@summary("Get pokemon")
op pokemon_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokemonDetail;

/** Colors used for sorting Pokémon in a Pokédex. The color listed in the Pokédex is usually the color most apparent or covering each Pokémon's body. No orange category exists; Pokémon that are primarily orange are listed as red or brown. */
@tag("pokemon")
@route("/api/v2/pokemon-color/")
@get
@summary("List pokemon colors")
op pokemon_color_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokemonColorSummaryList;

/** Colors used for sorting Pokémon in a Pokédex. The color listed in the Pokédex is usually the color most apparent or covering each Pokémon's body. No orange category exists; Pokémon that are primarily orange are listed as red or brown. */
@tag("pokemon")
@route("/api/v2/pokemon-color/{id}/")
@get
@summary("Get pokemon color")
op pokemon_color_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokemonColorDetail;

/** Some Pokémon may appear in one of multiple, visually different forms. These differences are purely cosmetic. For variations within a Pokémon species, which do differ in more than just visuals, the 'Pokémon' entity is used to represent such a variety. */
@tag("pokemon")
@route("/api/v2/pokemon-form/")
@get
@summary("List pokemon forms")
op pokemon_form_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokemonFormSummaryList;

/** Some Pokémon may appear in one of multiple, visually different forms. These differences are purely cosmetic. For variations within a Pokémon species, which do differ in more than just visuals, the 'Pokémon' entity is used to represent such a variety. */
@tag("pokemon")
@route("/api/v2/pokemon-form/{id}/")
@get
@summary("Get pokemon form")
op pokemon_form_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokemonFormDetail;

/** Habitats are generally different terrain Pokémon can be found in but can also be areas designated for rare or legendary Pokémon. */
@tag("pokemon")
@route("/api/v2/pokemon-habitat/")
@get
@summary("List pokemom habitas")
op pokemon_habitat_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokemonHabitatSummaryList;

/** Habitats are generally different terrain Pokémon can be found in but can also be areas designated for rare or legendary Pokémon. */
@tag("pokemon")
@route("/api/v2/pokemon-habitat/{id}/")
@get
@summary("Get pokemom habita")
op pokemon_habitat_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokemonHabitatDetail;

/** Shapes used for sorting Pokémon in a Pokédex. */
@tag("pokemon")
@route("/api/v2/pokemon-shape/")
@get
@summary("List pokemon shapes")
op pokemon_shape_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokemonShapeSummaryList;

/** Shapes used for sorting Pokémon in a Pokédex. */
@tag("pokemon")
@route("/api/v2/pokemon-shape/{id}/")
@get
@summary("Get pokemon shape")
op pokemon_shape_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokemonShapeDetail;

/** A Pokémon Species forms the basis for at least one Pokémon. Attributes of a Pokémon species are shared across all varieties of Pokémon within the species. A good example is Wormadam; Wormadam is the species which can be found in three different varieties, Wormadam-Trash, Wormadam-Sandy and Wormadam-Plant. */
@tag("pokemon")
@route("/api/v2/pokemon-species/")
@get
@summary("List pokemon species")
op pokemon_species_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokemonSpeciesSummaryList;

/** A Pokémon Species forms the basis for at least one Pokémon. Attributes of a Pokémon species are shared across all varieties of Pokémon within the species. A good example is Wormadam; Wormadam is the species which can be found in three different varieties, Wormadam-Trash, Wormadam-Sandy and Wormadam-Plant. */
@tag("pokemon")
@route("/api/v2/pokemon-species/{id}/")
@get
@summary("Get pokemon species")
op pokemon_species_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokemonSpeciesDetail;

/** Pokeathlon Stats are different attributes of a Pokémon's performance in Pokéathlons. In Pokéathlons, competitions happen on different courses; one for each of the different Pokéathlon stats. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9athlon) for greater detail. */
@tag("pokemon")
@route("/api/v2/pokeathlon-stat/")
@get
@summary("List pokeathlon stats")
op pokeathlon_stat_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedPokeathlonStatSummaryList;

/** Pokeathlon Stats are different attributes of a Pokémon's performance in Pokéathlons. In Pokéathlons, competitions happen on different courses; one for each of the different Pokéathlon stats. See [Bulbapedia](http://bulbapedia.bulbagarden.net/wiki/Pok%C3%A9athlon) for greater detail. */
@tag("pokemon")
@route("/api/v2/pokeathlon-stat/{id}/")
@get
@summary("Get pokeathlon stat")
op pokeathlon_stat_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): PokeathlonStatDetail;

/** A region is an organized area of the Pokémon world. Most often, the main difference between regions is the species of Pokémon that can be encountered within them. */
@tag("location")
@route("/api/v2/region/")
@get
@summary("List regions")
op region_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedRegionSummaryList;

/** A region is an organized area of the Pokémon world. Most often, the main difference between regions is the species of Pokémon that can be encountered within them. */
@tag("location")
@route("/api/v2/region/{id}/")
@get
@summary("Get region")
op region_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): RegionDetail;

/** Stats determine certain aspects of battles. Each Pokémon has a value for each stat which grows as they gain levels and can be altered momentarily by effects in battles. */
@tag("pokemon")
@route("/api/v2/stat/")
@get
@summary("List stats")
op stat_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedStatSummaryList;

/** Stats determine certain aspects of battles. Each Pokémon has a value for each stat which grows as they gain levels and can be altered momentarily by effects in battles. */
@tag("pokemon")
@route("/api/v2/stat/{id}/")
@get
@summary("Get stat")
op stat_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): StatDetail;

/** Super contest effects refer to the effects of moves when used in super contests. */
@tag("contests")
@route("/api/v2/super-contest-effect/")
@get
@summary("List super contest effects")
op super_contest_effect_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,
): PaginatedSuperContestEffectSummaryList;

/** Super contest effects refer to the effects of moves when used in super contests. */
@tag("contests")
@route("/api/v2/super-contest-effect/{id}/")
@get
@summary("Get super contest effect")
op super_contest_effect_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): SuperContestEffectDetail;

/** Types are properties for Pokémon and their moves. Each type has three properties: which types of Pokémon it is super effective against, which types of Pokémon it is not very effective against, and which types of Pokémon it is completely ineffective against. */
@tag("pokemon")
@route("/api/v2/type/")
@get
@summary("List types")
op type_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedTypeSummaryList;

/** Types are properties for Pokémon and their moves. Each type has three properties: which types of Pokémon it is super effective against, which types of Pokémon it is not very effective against, and which types of Pokémon it is completely ineffective against. */
@tag("pokemon")
@route("/api/v2/type/{id}/")
@get
@summary("Get types")
op type_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): TypeDetail;

/** Versions of the games, e.g., Red, Blue or Yellow. */
@tag("games")
@route("/api/v2/version/")
@get
@summary("List versions")
op version_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedVersionSummaryList;

/** Versions of the games, e.g., Red, Blue or Yellow. */
@tag("games")
@route("/api/v2/version/{id}/")
@get
@summary("Get version")
op version_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): VersionDetail;

/** Version groups categorize highly similar versions of the games. */
@tag("games")
@route("/api/v2/version-group/")
@get
@summary("List version groups")
op version_group_list(
  /** Number of results to return per page. */
  @query(#{ explode: true }) limit?: integer,

  /** The initial index from which to return the results. */
  @query(#{ explode: true }) offset?: integer,

  /**
   * > Only available locally and not at [pokeapi.co](https://pokeapi.co/docs/v2)
   * Case-insensitive query applied on the `name` property.
   */
  @query(#{ explode: true }) q?: string,
): PaginatedVersionGroupSummaryList;

/** Version groups categorize highly similar versions of the games. */
@tag("games")
@route("/api/v2/version-group/{id}/")
@get
@summary("Get version group")
op version_group_retrieve(
  /** This parameter can be a string or an integer. */
  @path id: string,
): VersionGroupDetail;

/** Handles Pokemon Encounters as a sub-resource. */
@tag("encounters")
@route("/api/v2/pokemon/{pokemon_id}/encounters")
@get
@summary("Get pokemon encounter")
op pokemon_encounters_list(
  /** A unique integer value identifying the Pokémon. */
  @path pokemon_id: integer,
): Body<PokemonEncounterResponse[]>;
