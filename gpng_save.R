# gpng_save.R -- save a ggplot to a "gpng" file: a normal PNG with the
# underlying chart data embedded in a zTXt chunk.
#
# Depends on: ggplot2, jsonlite, and inject_ztxt_chunk.R (source it first).

.GPNG_KEYWORD <- "gpng-data"
.GPNG_POSITIONAL_AES <- c("x", "y", "xmin", "xmax", "ymin", "ymax", "xend", "yend")

.gpng_col_type <- function(x) {
  if (is.numeric(x)) "number"
  else if (inherits(x, "Date") || inherits(x, "POSIXt")) "datetime"
  else if (is.logical(x)) "boolean"
  else "string"
}

.gpng_html_escape <- function(x) {
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  x <- gsub(">", "&gt;", x, fixed = TRUE)
  x
}

.gpng_table_html <- function(aes_names, labels, cols) {
  headers <- vapply(aes_names, function(nm) {
    lab <- labels[[nm]]
    if (is.null(lab) || !nzchar(lab)) nm else lab
  }, character(1))
  header_html <- paste0(
    "<th scope=\"col\">", .gpng_html_escape(headers), "</th>",
    collapse = ""
  )
  n <- nrow(cols)
  row_html <- vapply(seq_len(n), function(i) {
    cells <- vapply(aes_names, function(nm) {
      val <- cols[[nm]][i]
      paste0("<td>", .gpng_html_escape(format(val)), "</td>")
    }, character(1))
    paste0("<tr>", paste(cells, collapse = ""), "</tr>")
  }, character(1))
  paste0(
    "<table><caption>Underlying chart data</caption><thead><tr>", header_html,
    "</tr></thead><tbody>", paste(row_html, collapse = ""), "</tbody></table>"
  )
}

.gpng_auto_summary <- function(aes_names, cols) {
  n <- nrow(cols)
  parts <- vapply(aes_names, function(nm) {
    v <- cols[[nm]]
    if (is.numeric(v)) {
      sprintf(
        "%s ranging from %s to %s", nm,
        format(min(v, na.rm = TRUE)), format(max(v, na.rm = TRUE))
      )
    } else {
      lv <- unique(v)
      sprintf(
        "%s with %d distinct value%s", nm, length(lv),
        if (length(lv) == 1) "" else "s"
      )
    }
  }, character(1))
  sprintf(
    "Chart with %d data point%s. %s.",
    n, if (n == 1) "" else "s", paste(parts, collapse = "; ")
  )
}

#' Build the gpng JSON-able payload (as an R list) for a single ggplot.
#'
#' v0.1 scope: captures only the FIRST layer of the plot. Aesthetics are
#' included if they were explicitly mapped by the user, OR if they are one
#' of the core positional aesthetics (x/y/xmin/xmax/ymin/ymax/xend/yend) --
#' the latter rule exists so stat-computed values (e.g. bar/histogram
#' counts, which the user never explicitly maps but which the chart
#' visually encodes) are still captured. Unmapped style aesthetics
#' (colour, size, alpha, linetype, ...) that ggplot fills in with constant
#' defaults are deliberately excluded, since embedding them would
#' misleadingly imply they were data-driven.
#'
#' @param plot A ggplot object.
#' @param embed_raw_data If TRUE, also embed plot$data (the original,
#'   pre-stat-transformation input data frame) under `source_data`.
#' @return A named list, ready to be passed to jsonlite::toJSON().
build_gpng_payload <- function(plot, embed_raw_data = FALSE) {
  if (!inherits(plot, "ggplot")) stop("`plot` must be a ggplot object")
  if (length(plot$layers) == 0) stop("plot has no layers")
  if (length(plot$layers) > 1) {
    warning(
      "gpng v0.1 only captures the first layer's data; this plot has ",
      length(plot$layers), " layers. Later layers will not be embedded."
    )
  }

  built <- ggplot2::ggplot_build(plot)
  layer1_data <- built$data[[1]]

  top_mapping   <- plot$mapping
  layer_mapping <- plot$layers[[1]]$mapping
  user_mapped   <- union(names(top_mapping), names(layer_mapping))

  aes_names <- union(
    intersect(.GPNG_POSITIONAL_AES, names(layer1_data)),
    intersect(user_mapped, names(layer1_data))
  )
  if (length(aes_names) == 0) {
    stop("could not identify any data-bearing aesthetics in this plot")
  }

  cols <- layer1_data[aes_names]

  col_meta <- lapply(aes_names, function(nm) {
    list(name = nm, type = .gpng_col_type(cols[[nm]]), unit = NULL)
  })

  resolved_labels <- plot$labels[aes_names]
  resolved_labels <- resolved_labels[!vapply(resolved_labels, is.null, logical(1))]

  encoding <- as.list(stats::setNames(aes_names, aes_names))

  payload <- list(
    spec_version = "0.1",
    generator = paste0(
      "gpng (R) via ggplot2 ", as.character(utils::packageVersion("ggplot2"))
    ),
    created = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    columns = col_meta,
    data = as.list(cols),
    encoding = encoding,
    labels = resolved_labels,
    accessible_summary = .gpng_auto_summary(aes_names, cols),
    accessible_table_html = .gpng_table_html(aes_names, resolved_labels, cols)
  )

  if (isTRUE(embed_raw_data) && is.data.frame(plot$data) && nrow(plot$data) > 0) {
    payload$source_data <- as.list(plot$data)
  }

  payload
}

#' Save a ggplot as a "gpng": a normal PNG file with its underlying data
#' embedded in a zTXt chunk (keyword "gpng-data", JSON payload).
#'
#' The output file is a fully valid, ordinary PNG -- any image viewer,
#' browser, or document pipeline that doesn't know about gpng will display
#' it exactly as if `ggsave()` had been called directly.
#'
#' @param plot A ggplot object.
#' @param filename Output path. Must end in ".png".
#' @param ... Passed through to ggplot2::ggsave() (width, height, dpi, ...).
#' @param embed_raw_data Passed through to build_gpng_payload().
#' @param keyword zTXt keyword to store the payload under.
#' @return `filename`, invisibly.
gpng_save <- function(plot, filename, ..., embed_raw_data = FALSE,
                       keyword = .GPNG_KEYWORD) {
  if (!grepl("\\.png$", filename, ignore.case = TRUE)) {
    stop("gpng_save() currently only supports .png output (v0.1)")
  }

  ggplot2::ggsave(filename = filename, plot = plot, ...)

  payload  <- build_gpng_payload(plot, embed_raw_data = embed_raw_data)
  json_txt <- jsonlite::toJSON(
    payload, auto_unbox = TRUE, null = "null", na = "null", digits = NA
  )

  inject_ztxt_chunk(filename, keyword, json_txt)
  invisible(filename)
}
