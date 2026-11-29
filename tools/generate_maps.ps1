# Generates the scenario maps in data/maps/. Run from the project folder:
#   pwsh tools/generate_maps.ps1
# Symbols: . grass   ~ river   T forest   ^ hills (iron)

function New-Map {
    param($Name, $Description, $Seed, [scriptblock]$River, $Hills, $Forests, $Clear, $Colors)
    $W = 48; $H = 48
    $rng = [System.Random]::new($Seed)
    $g = New-Object 'char[,]' $H, $W
    for ($y = 0; $y -lt $H; $y++) { for ($x = 0; $x -lt $W; $x++) { $g[$y, $x] = '.' } }
    # forests
    for ($p = 0; $p -lt $Forests; $p++) {
        $cx = $rng.Next(1, $W - 1); $cy = $rng.Next(1, $H - 1); $r = $rng.Next(2, 5)
        for ($y = 0; $y -lt $H; $y++) { for ($x = 0; $x -lt $W; $x++) {
            if ((($x - $cx) * ($x - $cx) + ($y - $cy) * ($y - $cy)) -le $r * $r -and $rng.NextDouble() -lt 0.75) { $g[$y, $x] = 'T' } } }
    }
    # hills: @(cx, cy, radius)
    foreach ($hill in $Hills) {
        for ($y = 0; $y -lt $H; $y++) { for ($x = 0; $x -lt $W; $x++) {
            $dx = $x - $hill[0]; $dy = $y - $hill[1]
            if (($dx * $dx + $dy * $dy) -le $hill[2] * $hill[2] + $rng.Next(0, 4)) { $g[$y, $x] = '^' } } }
    }
    # starting area stays open: @(x0, y0, x1, y1)
    for ($y = $Clear[1]; $y -le $Clear[3]; $y++) { for ($x = $Clear[0]; $x -le $Clear[2]; $x++) { $g[$y, $x] = '.' } }
    # river last, so it cuts through everything
    for ($y = 0; $y -lt $H; $y++) { for ($x = 0; $x -lt $W; $x++) { if (& $River $x $y) { $g[$y, $x] = '~' } } }
    $rows = @(); for ($y = 0; $y -lt $H; $y++) { $s = ''; for ($x = 0; $x -lt $W; $x++) { $s += $g[$y, $x] }; $rows += $s }
    $obj = [ordered]@{ name = $Name; description = $Description; width = $W; height = $H
        start_funds = 1500; start_goods = [ordered]@{ food = 50 }; start_year = 112
        legend = '. grass, ~ river, T forest, ^ hills (iron)'; terrain_colors = $Colors; rows = $rows }
    $obj | ConvertTo-Json -Depth 5 | Set-Content "data/maps/$($Name.ToLower() -replace '[^a-z]+','_').json"
}

# The River Town: a broad river winding south through a fertile plain.
New-Map -Name 'River Town' -Description 'A fertile plain split by a wide, slow river.' -Seed 21 `
    -River { param($x, $y) $c = [int](22 + 7 * [Math]::Sin($y / 8.0)); ($x -ge $c - 2) -and ($x -le $c + 1) } `
    -Hills @(@(44, 44, 4), @(3, 45, 3)) -Forests 10 -Clear @(2, 14, 14, 34) -Colors ([ordered]@{})

# The Iron Road: ore-rich hills in the north-west, the river along the east edge.
New-Map -Name 'Iron Road' -Description 'Ore hills in the north-west, a river road to the coast in the east.' -Seed 77 `
    -River { param($x, $y) $c = [int](41 + 2 * [Math]::Sin($y / 5.0)); ($x -ge $c - 1) -and ($x -le $c + 1) } `
    -Hills @(@(7, 8, 8), @(17, 3, 5), @(3, 20, 4)) -Forests 14 -Clear @(16, 20, 34, 36) -Colors ([ordered]@{})

# Winter at the Border: snow-covered valley, frozen river in the north, hills in the south-east.
New-Map -Name 'Winter Border' -Description 'A cold valley on the edge of the empire.' -Seed 5 `
    -River { param($x, $y) $c = [int](9 + 3 * [Math]::Sin($x / 6.0)); ($y -ge $c - 1) -and ($y -le $c + 1) } `
    -Hills @(@(40, 40, 7), @(8, 43, 4)) -Forests 16 -Clear @(12, 18, 32, 32) `
    -Colors ([ordered]@{ grass = '#c9d3cf'; forest = '#3f5f4a'; water = '#7c9bb8'; rock = '#9a9a9c' })
