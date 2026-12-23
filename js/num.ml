(** JavaScript numbers. *)

external min : float -> float -> float = "min" [@@mel.scope "Math"]
external max : float -> float -> float = "max" [@@mel.scope "Math"]
external round : float -> float = "round" [@@mel.scope "Math"]
external trunc : float -> float = "trunc" [@@mel.scope "Math"]
external is_finite : float -> bool = "isFinite" [@@mel.scope "Number"]
external is_integer : float -> bool = "isInteger" [@@mel.scope "Number"]
external to_string : float -> string = "String"
external of_text : string -> float = "Number"
external fixed : float -> int -> string = "toFixed" [@@mel.send]
external is_safe : float -> bool = "isSafeInteger" [@@mel.scope "Number"]

external to_int : float -> int = "%identity"
(** A whole number as it is; [int_of_float] would keep 32 bits of it. *)

external show : int -> string = "String"

(** The sum of two whole numbers beyond the 32 bits of [+]. *)
let plus : int -> int -> int = [%mel.raw "(a, b) => a + b"]

let nan : float = [%mel.raw "NaN"]
let fixed2 value = fixed value 2
