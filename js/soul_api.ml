(** The [soul] namespace of the npm package. *)

let trait (trait : Soul.trait) =
  Json.record
    [ ("principle", Json.text trait.principle); ("provenance", Json.text trait.provenance) ]

let questlogSoulEssence = Soul.essence
let questlogSoulTraits = Json.list trait Soul.traits

let questlogSoul =
  Json.record
    [
      ("slug", Json.text Soul.manager.slug);
      ("name", Json.text Soul.manager.name);
      ("description", Json.text Soul.manager.description);
      ("essence", Json.text questlogSoulEssence);
      ("traits", questlogSoulTraits);
    ]

let renderQuestlogSoulPromptFoundation soul =
  let soul = Given.default questlogSoul soul in
  let text name = Json.display (Json.get soul name) in
  Soul.render
    {
      slug = text "slug";
      name = text "name";
      description = text "description";
      essence = text "essence";
      traits =
        List.map
          (fun trait ->
            {
              Soul.principle = Json.display (Json.get trait "principle");
              provenance = Json.display (Json.get trait "provenance");
            })
          (Json.items (Json.get soul "traits"));
    }
