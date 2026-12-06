# Read only the metadata of an IVT file (no value decoding)

Much faster than
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
when you only need the codebook: table identity, dimension members,
geographic identifiers (names + DGUIDs) and footnotes.

## Usage

``` r
ivt_metadata(path)

# S3 method for class 'ivt_metadata'
format(x, width = getOption("width"), max_members = 4L, ...)

# S3 method for class 'ivt_metadata'
print(x, ...)
```

## Arguments

- path:

  Path to an `.ivt` file.

- x:

  The metadata list `ivt_metadata()` returned.

- width:

  Width of the printed lines; longer rows are cut to it.

- max_members:

  How many of a dimension's first members to list.

- ...:

  Passed from [`print()`](https://rdrr.io/r/base/print.html) to
  [`format()`](https://rdrr.io/r/base/format.html); otherwise unused.

## Value

A list of metadata (see
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)).
It prints as a summary – titles, the size of the published grid, one row
per dimension with its first members, the geography's levels and columns
– a cheap way to see what a file holds before converting it; it is
otherwise an ordinary list.

[`format()`](https://rdrr.io/r/base/format.html) returns the printed
lines as a character vector,
[`print()`](https://rdrr.io/r/base/print.html) its argument, invisibly.

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
meta <- ivt_metadata(path)
meta
#> <IVT metadata: 98100044>
#> title       Type of collective dwelling and collective dwellings occupied by
#>             usual residents and population in collective dwellings: Canada,
#>             provinces and territories
#> title (fr)  Type de logement collectif et logements collectifs occupés par des
#>             résidents habituels et population dans les logements collectifs :
#>             Canada, provinces et territoires
#> universe    Persons in collective dwellings and collective dwellings occupied
#>             by usual residents, 2021 Census — 100% data
#> decimals    0
#> grid        14 x 16 x 2 = 448 cells in the published table
#> 
#> dimensions (3), in `$dimensions`
#>      members             name
#>   1  14       geography  Geography
#>   2  16                  Type of collective dwelling (16) / Type de logement ...
#>   3  2                   Collective dwellings occupied by usual residents and...
#> 
#> first members
#>   2  Total - Type of collective dwelling; Health care and related facilities;...
#>   3  Collective dwellings occupied by usual residents; Population in collecti...
#> 
#> geography, in `$geographies`: 14 members: Country (1), Province or territory
#>   (13)
#>   columns  geo_label, geo_name, geo_uid, geo_label_fr, geo_name_fr, geo_level...
#> 
#> also: `$footnotes` (10); `$dqf_legend` (7); `$view`; `$dimensions[[k]]$members`
meta$dimensions
#> [[1]]
#> [[1]]$name
#> [1] "Geography"
#> 
#> [[1]]$name_fr
#> [1] NA
#> 
#> [[1]]$text
#> [1] NA
#> 
#> [[1]]$text_fr
#> [1] NA
#> 
#> [[1]]$count
#> [1] 14
#> 
#> [[1]]$type
#> [1] 4
#> 
#> [[1]]$is_geography
#> [1] TRUE
#> 
#> [[1]]$members
#> NULL
#> 
#> [[1]]$members_fr
#> NULL
#> 
#> [[1]]$ordinal
#> NULL
#> 
#> [[1]]$description
#> NULL
#> 
#> [[1]]$description_fr
#> NULL
#> 
#> [[1]]$attributes
#> NULL
#> 
#> [[1]]$groups
#> NULL
#> 
#> 
#> [[2]]
#> [[2]]$name
#> [1] "Type of collective dwelling (16)"
#> 
#> [[2]]$name_fr
#> [1] "Type de logement collectif (16)"
#> 
#> [[2]]$text
#> [1] NA
#> 
#> [[2]]$text_fr
#> [1] NA
#> 
#> [[2]]$count
#> [1] 16
#> 
#> [[2]]$type
#> [1] 4
#> 
#> [[2]]$is_geography
#> [1] FALSE
#> 
#> [[2]]$members
#>  [1] "Total - Type of collective dwelling"                                                             
#>  [2] "  Health care and related facilities"                                                            
#>  [3] "    Hospitals"                                                                                   
#>  [4] "    Nursing homes"                                                                               
#>  [5] "    Residences for senior citizens"                                                              
#>  [6] "    Facilities that are a mix of both a nursing home and a residence for senior citizens"        
#>  [7] "    Residential care facilities such as group homes for persons with disabilities and addictions"
#>  [8] "  Correctional and custodial facilities"                                                         
#>  [9] "  Shelters"                                                                                      
#> [10] "  Service collective dwellings"                                                                  
#> [11] "    Lodging and rooming houses"                                                                  
#> [12] "    Hotels, motels and other establishments with temporary accommodation services"               
#> [13] "    Other service collective dwellings"                                                          
#> [14] "  Religious establishments"                                                                      
#> [15] "  Hutterite colonies"                                                                            
#> [16] "  Other collective dwellings"                                                                    
#> 
#> [[2]]$members_fr
#>  [1] "Total - Type de logement collectif"                                                                                                    
#>  [2] "  Établissements de soins de santé et établissements connexes"                                                                         
#>  [3] "    Hôpitaux"                                                                                                                          
#>  [4] "    Établissements de soins infirmiers"                                                                                                
#>  [5] "    Résidences pour personnes âgées"                                                                                                   
#>  [6] "    Établissements qui sont une combinaison d’un établissement de soins infirmiers et d’une résidence pour personnes âgées"            
#>  [7] "    Établissements de soins pour bénéficiaires internes comme un foyer collectif pour personnes ayant une incapacité ou une dépendance"
#>  [8] "  Établissements correctionnels et de détention"                                                                                       
#>  [9] "  Refuges"                                                                                                                             
#> [10] "  Logements collectifs offrant des services"                                                                                           
#> [11] "    Maisons de chambres et pensions"                                                                                                   
#> [12] "    Hôtels, motels et autres établissements offrant des services d'hébergement temporaire"                                             
#> [13] "    Autres logements collectifs offrant des services"                                                                                  
#> [14] "  Établissements religieux"                                                                                                            
#> [15] "  Colonies huttérites"                                                                                                                 
#> [16] "  Autres logements collectifs"                                                                                                         
#> 
#> [[2]]$ordinal
#>  [1]  1  2  3  4  5  6  7  8  9 10 11 12 13 14 15 16
#> 
#> [[2]]$description
#> NULL
#> 
#> [[2]]$description_fr
#> NULL
#> 
#> [[2]]$decimals
#> NULL
#> 
#> [[2]]$sort
#> NULL
#> 
#> [[2]]$order
#> NULL
#> 
#> [[2]]$attributes
#> NULL
#> 
#> [[2]]$groups
#> NULL
#> 
#> 
#> [[3]]
#> [[3]]$name
#> [1] "Collective dwellings occupied by usual residents and population in collective dwellings (2)"
#> 
#> [[3]]$name_fr
#> [1] "Logements collectifs occupés par des résidents habituels et population dans les logements collectifs (2)"
#> 
#> [[3]]$text
#> [1] NA
#> 
#> [[3]]$text_fr
#> [1] NA
#> 
#> [[3]]$count
#> [1] 2
#> 
#> [[3]]$type
#> [1] 1
#> 
#> [[3]]$is_geography
#> [1] FALSE
#> 
#> [[3]]$members
#> [1] "Collective dwellings occupied by usual residents"
#> [2] "Population in collective dwellings"              
#> 
#> [[3]]$members_fr
#> [1] "Logements collectifs occupés par des résidents habituels"
#> [2] "Population dans les logements collectifs"                
#> 
#> [[3]]$ordinal
#> [1] 1 2
#> 
#> [[3]]$description
#> NULL
#> 
#> [[3]]$description_fr
#> NULL
#> 
#> [[3]]$decimals
#> NULL
#> 
#> [[3]]$sort
#> NULL
#> 
#> [[3]]$order
#> NULL
#> 
#> [[3]]$attributes
#> NULL
#> 
#> [[3]]$groups
#> NULL
#> 
#> 
```
