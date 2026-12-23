(** Random numbers and signatures. *)

let random_hex : int -> string =
  [%mel.raw "size => process.getBuiltinModule('node:crypto').randomBytes(size).toString('hex')"]

(** A number from 0 up to a limit of a few thousand. *)
let random_below : int -> int =
  [%mel.raw "limit => process.getBuiltinModule('node:crypto').randomBytes(2).readUInt16BE() % limit"]

let sign : string -> string -> string =
  [%mel.raw
    "(key, message) => process.getBuiltinModule('node:crypto').createHmac('sha256', key).update(message).digest('hex')"]

(** The signature in hexadecimal digits. *)
let hmac_sha256 ~key message = sign key message
