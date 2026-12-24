#line 2 "Tables.metal"
// What a family works out once per picture and then only looks up. A sample passes many outlines, and none of them
// depends on the sample, so this makes drawing several times faster.
//
// The table is one list of pairs: two per colour (Glass Crests: a tint for each crest, the glass, its reflection of the
// sky), then outlines, layer after layer, then the drifts of colour behind the glass. Horizon Light needs fine
// outlines and nothing else, so its outlines take all the room.

typedef device const float2 *Table;

constant uint GLASS = SOL_LAYERS, SKY = SOL_LAYERS + 1;
constant uint OUTLINES = 2 * (SOL_LAYERS + 2), DRIFTS = OUTLINES + SOL_LAYERS * SOL_EDGE;

/// Width and height the tables cover. They reach beyond the picture, because glass bends the view past its edge.
static float2 covered(constant SolScene &s) { return float2(aspect(s), 1) + 2 * SOL_MARGIN; }

/// An outline at one x: its height and how steep it is.
struct Edge { float y; float slope; };

/// The layer and the x that an entry of the outlines is for, with `count` points per layer.
struct Point { uint layer; float x; };
static Point outlinePoint(uint at, uint count, constant SolScene &s) {
    uint k = at - OUTLINES;
    return Point{k / count, float(k % count) / float(count - 1) * covered(s).x - SOL_MARGIN};
}

/// The pair stored for a layer at x, between two points. `rise` is how fast the first number changes with x.
static float2 outline(float x, int layer, uint count, constant SolScene &s, Table table, thread float &rise) {
    float points = float(count - 1) / covered(s).x;
    float at = clamp((x + SOL_MARGIN) * points, 0.0, float(count - 1));
    uint j = min(uint(at), count - 2), k = OUTLINES + uint(layer) * count + j;
    float2 a = table[k], b = table[k + 1];
    rise = (b.x - a.x) * points;
    return mix(a, b, at - float(j));
}

static Edge edgeAt(float x, int layer, constant SolScene &s, Table table) {
    float rise;
    float2 e = outline(x, layer, SOL_EDGE, s, table, rise);
    return Edge{e.x, e.y};
}
