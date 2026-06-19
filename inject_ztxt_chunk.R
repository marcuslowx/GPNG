# inject_ztxt_chunk.R -- low-level PNG zTXt chunk writer, no external deps.

.crc32_poly <- as.integer(0xEDB88320 - 2^32)

.crc32_table <- local({
  tbl <- integer(256)
  for (n in 0:255) {
    c <- as.integer(n)
    for (k in 1:8) {
      c <- if (bitwAnd(c, 1L) != 0L) bitwXor(bitwShiftR(c, 1L), .crc32_poly) else bitwShiftR(c, 1L)
    }
    tbl[n + 1L] <- c
  }
  tbl
})

.crc32 <- function(raw_vec) {
  crc <- -1L
  for (b in as.integer(raw_vec)) {
    idx <- bitwXor(bitwAnd(crc, 0xFFL), b) + 1L
    crc <- bitwXor(.crc32_table[idx], bitwShiftR(crc, 8L))
  }
  bitwNot(crc)
}

.int32_to_be_raw <- function(x) {
  as.raw(c(bitwAnd(bitwShiftR(x, 24L), 0xFFL),
           bitwAnd(bitwShiftR(x, 16L), 0xFFL),
           bitwAnd(bitwShiftR(x, 8L), 0xFFL),
           bitwAnd(x, 0xFFL)))
}

.uint32_to_be_raw <- function(x) {
  if (x > 2147483647) x <- as.integer(x - 2^32)
  .int32_to_be_raw(as.integer(x))
}

#' Locate the byte offset of the IEND chunk in a PNG file's raw bytes.
.find_iend_offset <- function(png_bytes) {
  sig_len <- 8L
  pos <- sig_len + 1L  # 1-indexed, first byte after signature
  n <- length(png_bytes)
  while (pos <= n) {
    len_bytes <- png_bytes[pos:(pos + 3L)]
    chunk_len <- sum(as.integer(len_bytes) * c(16777216L, 65536L, 256L, 1L))
    type_bytes <- png_bytes[(pos + 4L):(pos + 7L)]
    type_str <- rawToChar(type_bytes)
    if (type_str == "IEND") return(pos)
    pos <- pos + 4L + 4L + chunk_len + 4L  # length + type + data + crc
  }
  stop("IEND chunk not found -- file does not look like a valid PNG")
}

#' Build a complete zTXt chunk (length + type + data + crc) as a raw vector.
#'
#' @param keyword Latin-1 keyword, 1-79 bytes, no leading/trailing/double spaces.
#' @param text Character string (will be UTF-8 encoded then zlib-compressed).
.build_ztxt_chunk <- function(keyword, text) {
  if (nchar(keyword, type = "bytes") < 1 || nchar(keyword, type = "bytes") > 79) {
    stop("keyword must be 1-79 bytes")
  }
  keyword_raw <- charToRaw(keyword)
  null_sep    <- as.raw(0x00)
  comp_method <- as.raw(0x00)  # 0 = zlib/deflate, the only method PNG defines
  text_raw    <- charToRaw(enc2utf8(text))
  compressed  <- memCompress(text_raw, type = "gzip")  # produces a zlib (RFC1950) stream

  chunk_data <- c(keyword_raw, null_sep, comp_method, compressed)
  chunk_type <- charToRaw("zTXt")

  len_field <- .uint32_to_be_raw(length(chunk_data))
  crc_val   <- .crc32(c(chunk_type, chunk_data))
  crc_field <- .uint32_to_be_raw(if (crc_val < 0) crc_val + 2^32 else crc_val)

  c(len_field, chunk_type, chunk_data, crc_field)
}

#' Insert a zTXt chunk containing `text` under `keyword` into an existing PNG file.
#'
#' Reads `path`, splices a new zTXt chunk in immediately before the IEND
#' chunk, and writes the result to `out_path` (defaults to overwriting `path`).
#' Any standard PNG reader that doesn't recognise the keyword will simply
#' ignore this chunk and display the image normally.
#'
#' @param path Path to an existing PNG file.
#' @param keyword Chunk keyword, e.g. "gpng-data".
#' @param text The (uncompressed) text payload, typically a JSON string.
#' @param out_path Output path. Defaults to overwriting `path`.
#' @return `out_path`, invisibly.
inject_ztxt_chunk <- function(path, keyword, text, out_path = path) {
  png_bytes <- readBin(path, what = "raw", n = file.info(path)$size)
  sig <- png_bytes[1:8]
  expected_sig <- as.raw(c(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A))
  if (!identical(sig, expected_sig)) stop("not a valid PNG file (bad signature)")

  iend_pos <- .find_iend_offset(png_bytes)
  new_chunk <- .build_ztxt_chunk(keyword, text)

  result <- c(png_bytes[1:(iend_pos - 1L)], new_chunk, png_bytes[iend_pos:length(png_bytes)])
  writeBin(result, out_path)
  invisible(out_path)
}

#' Read back a zTXt chunk with a given keyword from a PNG file.
#' (Provided for testing / round-tripping; not required for writing gpng files.)
read_ztxt_chunk <- function(path, keyword) {
  png_bytes <- readBin(path, what = "raw", n = file.info(path)$size)
  pos <- 9L
  n <- length(png_bytes)
  while (pos <= n) {
    len_bytes <- png_bytes[pos:(pos + 3L)]
    chunk_len <- sum(as.integer(len_bytes) * c(16777216L, 65536L, 256L, 1L))
    type_str <- rawToChar(png_bytes[(pos + 4L):(pos + 7L)])
    data_start <- pos + 8L
    if (type_str == "zTXt") {
      data <- png_bytes[data_start:(data_start + chunk_len - 1L)]
      null_idx <- which(data == as.raw(0x00))[1]
      kw <- rawToChar(data[1:(null_idx - 1L)])
      if (kw == keyword) {
        compressed <- data[(null_idx + 2L):length(data)]  # skip null + comp-method byte
        decompressed <- memDecompress(compressed, type = "gzip", asChar = TRUE)
        return(decompressed)
      }
    }
    if (type_str == "IEND") break
    pos <- pos + 4L + 4L + chunk_len + 4L
  }
  NULL
}
