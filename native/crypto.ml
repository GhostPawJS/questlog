(** Random numbers and signatures. *)

external random : int -> string = "questlog_random"

let hex bytes =
  let digit value = "0123456789abcdef".[value] in
  String.init
    (2 * String.length bytes)
    (fun at ->
      let byte = Char.code bytes.[at / 2] in
      digit (if at land 1 = 0 then byte lsr 4 else byte land 15))

let random_hex size = hex (random size)

(** A number from 0 up to a limit of a few thousand. *)
let random_below limit = String.get_uint16_be (random 2) 0 mod limit

(* {1 SHA-256} *)

let constants =
  [|
    0x428a2f98; 0x71374491; 0xb5c0fbcf; 0xe9b5dba5; 0x3956c25b; 0x59f111f1; 0x923f82a4; 0xab1c5ed5;
    0xd807aa98; 0x12835b01; 0x243185be; 0x550c7dc3; 0x72be5d74; 0x80deb1fe; 0x9bdc06a7; 0xc19bf174;
    0xe49b69c1; 0xefbe4786; 0x0fc19dc6; 0x240ca1cc; 0x2de92c6f; 0x4a7484aa; 0x5cb0a9dc; 0x76f988da;
    0x983e5152; 0xa831c66d; 0xb00327c8; 0xbf597fc7; 0xc6e00bf3; 0xd5a79147; 0x06ca6351; 0x14292967;
    0x27b70a85; 0x2e1b2138; 0x4d2c6dfc; 0x53380d13; 0x650a7354; 0x766a0abb; 0x81c2c92e; 0x92722c85;
    0xa2bfe8a1; 0xa81a664b; 0xc24b8b70; 0xc76c51a3; 0xd192e819; 0xd6990624; 0xf40e3585; 0x106aa070;
    0x19a4c116; 0x1e376c08; 0x2748774c; 0x34b0bcb5; 0x391c0cb3; 0x4ed8aa4a; 0x5b9cca4f; 0x682e6ff3;
    0x748f82ee; 0x78a5636f; 0x84c87814; 0x8cc70208; 0x90befffa; 0xa4506ceb; 0xbef9a3f7; 0xc67178f2;
  |]

let mask = 0xffffffff
let turn word by = ((word lsr by) lor (word lsl (32 - by))) land mask

let sha256 message =
  let size = String.length message in
  let padded = Bytes.make ((size + 72) / 64 * 64) '\000' in
  Bytes.blit_string message 0 padded 0 size;
  Bytes.set padded size '\x80';
  Bytes.set_int64_be padded (Bytes.length padded - 8) (Int64.of_int (8 * size));
  let state =
    [|
      0x6a09e667; 0xbb67ae85; 0x3c6ef372; 0xa54ff53a; 0x510e527f; 0x9b05688c; 0x1f83d9ab; 0x5be0cd19;
    |]
  in
  let words = Array.make 64 0 in
  for block = 0 to (Bytes.length padded / 64) - 1 do
    for at = 0 to 15 do
      words.(at) <- Int32.to_int (Bytes.get_int32_be padded ((64 * block) + (4 * at))) land mask
    done;
    for at = 16 to 63 do
      let early = words.(at - 15) and late = words.(at - 2) in
      let s0 = turn early 7 lxor turn early 18 lxor (early lsr 3) in
      let s1 = turn late 17 lxor turn late 19 lxor (late lsr 10) in
      words.(at) <- (words.(at - 16) + s0 + words.(at - 7) + s1) land mask
    done;
    let rec rounds at a b c d e f g h =
      if at = 64 then List.iteri (fun i v -> state.(i) <- (state.(i) + v) land mask) [ a; b; c; d; e; f; g; h ]
      else
        let s1 = turn e 6 lxor turn e 11 lxor turn e 25 and choice = e land f lxor (lnot e land g) in
        let first = h + s1 + choice + constants.(at) + words.(at) in
        let s0 = turn a 2 lxor turn a 13 lxor turn a 22 in
        let majority = a land b lxor (a land c) lxor (b land c) in
        rounds (at + 1) ((first + s0 + majority) land mask) a b c ((d + first) land mask) e f g
    in
    rounds 0 state.(0) state.(1) state.(2) state.(3) state.(4) state.(5) state.(6) state.(7)
  done;
  let digest = Bytes.create 32 in
  Array.iteri (fun at word -> Bytes.set_int32_be digest (4 * at) (Int32.of_int word)) state;
  Bytes.unsafe_to_string digest

(** The signature in hexadecimal digits. *)
let hmac_sha256 ~key message =
  let key = Unicode.well_formed key and message = Unicode.well_formed message in
  let key = if String.length key > 64 then sha256 key else key in
  let pad with_ =
    String.init 64 (fun at ->
        Char.chr (with_ lxor if at < String.length key then Char.code key.[at] else 0))
  in
  hex (sha256 (pad 0x5c ^ sha256 (pad 0x36 ^ message)))
