# Split a combined geography label into its parts

Many tables write a region as one display string that carries more than
a name: `"Vancouver (5915022) CY 00000"`, `"East Kootenay, RD (5901)"`,
`"Canada [000000000]"`, `"1001101 - Division No. 1, Subd. V"`. Where the
file also *declares* the identifier in a column of its own,
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
reports it as `geo_uid`. Where it does not – a table with no geography
dimension, whose regional dimension is an ordinary data dimension – the
label is reported whole, and this helper is the way to take it apart
yourself.

## Usage

``` r
ivt_parse_geo_label(label)
```

## Arguments

- label:

  A character vector of labels (leading indentation is ignored).

## Value

A tibble with one row per label: `label` (as given), `name`, `geo_uid`
(the code, as text), `type` (the geography-type abbreviation, from its
own token or a `", <ABBR>"` name suffix), `flag` (the data-quality
flag), `tnr` (the non-response rate, as text) and `matched` (did a
pattern apply).

## Details

It recognises the four shapes seen in StatCan's files, tried in this
order:

- `"<name> (<code>) [<type>] <flag> [(<rate>%)]"` – census tables;

- `"<name> (<code>)"` – custom extracts;

- `"<name> [<code>]"` – Census of Agriculture;

- `"<code> - <name>"` (a code of 3 to 12 digits) – Business Register.

This is pattern matching on text, **not** something the file states:
nothing checks the result against a declared column, and a label of
another shape comes back with `geo_uid = NA` and the whole (trimmed)
label as its `name`. Check `matched` and a few rows before relying on
it.

## See also

[`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md),
which returns the labels of every dimension.

## Examples

``` r
ivt_parse_geo_label(c("Vancouver (5915022) CY 00000",
                      "East Kootenay, RD (5901)",
                      "Canada [000000000]",
                      "3520 - Toronto Division",
                      "Atlantic provinces"))
#> # A tibble: 5 × 7
#>   label                        name            geo_uid type  flag  tnr   matched
#>   <chr>                        <chr>           <chr>   <chr> <chr> <chr> <lgl>  
#> 1 Vancouver (5915022) CY 00000 Vancouver       5915022 CY    00000 NA    TRUE   
#> 2 East Kootenay, RD (5901)     East Kootenay,… 5901    RD    NA    NA    TRUE   
#> 3 Canada [000000000]           Canada          000000… NA    NA    NA    TRUE   
#> 4 3520 - Toronto Division      Toronto Divisi… 3520    NA    NA    NA    TRUE   
#> 5 Atlantic provinces           Atlantic provi… NA      NA    NA    NA    FALSE  
```
