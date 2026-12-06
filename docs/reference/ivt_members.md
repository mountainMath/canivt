# Member levels of an IVT table

One row per member of every **data** dimension, in the file's member
order.
[`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)
uses it to turn dimension columns into factors whose levels cover all
members, and
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
stores it in the Parquet's metadata.

## Usage

``` r
ivt_members(
  x,
  trim_labels = TRUE,
  dim_names = c("slug", "label"),
  language = "en",
  unique_labels = TRUE
)
```

## Arguments

- x:

  An `ivt` object from
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md).

- trim_labels, dim_names, language:

  As for
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md),
  whose output the levels are joined to. Both languages' labels are
  always returned; `language` only sets the language of `column` under
  `dim_names = "label"`.

- unique_labels:

  As for
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md):
  `TRUE` (default) makes `level` unique within its dimension, `FALSE`
  gives the label as the file declares it, trimmed.

## Value

A tibble:

- `column`, `dimension`, `dimension_fr` – the tidy column name and the
  dimension's name;

- `member_id` (1-based, StatCan's member id) and `ordinal`;

- `label` – the member name as the file declares it, indentation
  included; `level` / `level_fr` – the label as
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)
  writes it: trimmed and made unique within the dimension (a shared name
  is qualified by its ancestors, `"Male > 0 to 4 years"`, then by its
  member id);

- `depth`, `parent_id` – the hierarchy the label indentation implies;

- `description`, `description_fr` – the member's own text, such as an
  indicator's definition;

- `decimals`, `sort`, `order` – the file's display decimals and ranks
  for the member, verbatim (values are never rounded);

- `attr_<name>` – any further text column the dimension declares, such
  as a classification code or a unit of measure.

A column is `NA` where the file declares nothing for it.

## Details

Geography is not included: it is an identifier to join on (`geo_uid`),
not a category. Its members are `metadata$geographies`.

## See also

[`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
ivt_members(ivt)
#> # A tibble: 18 × 15
#>    column    dimension dimension_fr member_id ordinal label level level_fr depth
#>    <chr>     <chr>     <chr>            <int>   <int> <chr> <chr> <chr>    <int>
#>  1 type      Type of … Type de log…         1       1 "Tot… Tota… Total -…     0
#>  2 type      Type of … Type de log…         2       2 "  H… Heal… Établis…     1
#>  3 type      Type of … Type de log…         3       3 "   … Hosp… Hôpitaux     2
#>  4 type      Type of … Type de log…         4       4 "   … Nurs… Établis…     2
#>  5 type      Type of … Type de log…         5       5 "   … Resi… Résiden…     2
#>  6 type      Type of … Type de log…         6       6 "   … Faci… Établis…     2
#>  7 type      Type of … Type de log…         7       7 "   … Resi… Établis…     2
#>  8 type      Type of … Type de log…         8       8 "  C… Corr… Établis…     1
#>  9 type      Type of … Type de log…         9       9 "  S… Shel… Refuges      1
#> 10 type      Type of … Type de log…        10      10 "  S… Serv… Logemen…     1
#> 11 type      Type of … Type de log…        11      11 "   … Lodg… Maisons…     2
#> 12 type      Type of … Type de log…        12      12 "   … Hote… Hôtels,…     2
#> 13 type      Type of … Type de log…        13      13 "   … Othe… Autres …     2
#> 14 type      Type of … Type de log…        14      14 "  R… Reli… Établis…     1
#> 15 type      Type of … Type de log…        15      15 "  H… Hutt… Colonie…     1
#> 16 type      Type of … Type de log…        16      16 "  O… Othe… Autres …     1
#> 17 collecti… Collecti… Logements c…         1       1 "Col… Coll… Logemen…     0
#> 18 collecti… Collecti… Logements c…         2       2 "Pop… Popu… Populat…     0
#> # ℹ 6 more variables: parent_id <int>, description <chr>, description_fr <chr>,
#> #   decimals <int>, sort <int>, order <int>
```
