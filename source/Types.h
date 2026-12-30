// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#ifndef TYPES_H
#define TYPES_H

#include <vector>
#include <algorithm>
#include <glm/glm.hpp>
#include <string>
#include <unordered_map>
#include <cstdint>
#include <memory>

// A block's id: 16 bits (0 = air), so a game can have up to 65535 kinds of block (it was 255). Saves and the network use names / u16.
using BlockId = uint16_t;
constexpr unsigned kMaxBlockId = 65535;

// Forward declaration for custom 3D model support
class AnimatedModel;

const int CHUNK_WIDTH = 16;
const int CHUNK_HEIGHT = 256;
const int CHUNK_SIZE = CHUNK_WIDTH;

// --- Vertex Structure for GPU Chunk Meshing ---
struct Vertex {
    float posX, posY, posZ;
    float tintR, tintG, tintB;
    float texCoordX, texCoordY;
    float baseLayer;
    float overlayLayer;
    float tintBase;
    float tintOverlay;
    float faceShading;      // face direction shading x ambient occlusion
    // Light at this corner (0..1): sunlight, then red, green, blue block light (Light.h).
    // Smoothed over the cells around the corner. Only chunk meshes fill these in.
    float lightSky = 1.0f, lightR = 0.0f, lightG = 0.0f, lightB = 0.0f;
    float sunTint = 0.0f;   // the sunlight's colour here (light::sunColour code; 0 = white)
};

struct FaceDefinition {
    int baseLayer = -1;
    int overlayLayer = -1;
    bool tintBase = false;
    bool tintOverlay = true;
};

// --- Bounding Box Structure for Collisions and Selection ---
struct BoundingBox {
    glm::vec3 min = glm::vec3(0.0f, 0.0f, 0.0f);
    glm::vec3 max = glm::vec3(1.0f, 1.0f, 1.0f);
};

// --- Door Group and State Properties ---
struct DoorProperty {
    bool isDoor = false;
    bool isTopHalf = false;
    bool isRightHinge = false; // For double door symmetry (left vs right swing)
};

// Aliased as BlockProperty or BlockType for compatibility
struct BlockProperty {
    BlockId id = 0;

    std::string name;
    std::string description;   // the name players see ("Oak Log"); "" = made from `name`
    glm::vec3 defaultTint = glm::vec3(1.0f);
    FaceDefinition faces[6]; // 0: +X, 1: -X, 2: +Y (Top), 3: -Y (Bottom), 4: +Z, 5: -Z
    bool isTransparent = false;
    bool isCutout = false;   // Alpha-tested (leaves, plants): opaque pass, shader discards transparent texels
    bool connectedTexture = false;   // connected_texture = true: glass whose frame joins its neighbours (Settings > Connected Glass)
    bool isLeaves = false;   // waves like leaves (BlockDefs.cpp): "Fast leaves" hides the faces between them
    bool isWalkable = true;
    bool isSelectable = true;
    bool cullModel = false;    // cull = true (with blend): its faces are one-sided like a glass block's, so the far side and the back of a rim are never seen through it
    bool blendModel = false;   // a model block with see-through texels (glass pane, light ray): drawn blended, last, far to near, without depth writes
    bool hasSelectionBox = false;   // selection_box (SelectionBox.h): aim at, and outline, only this part of the cell
    float collisionHeight = 1.0f;   // collision_height = 1.5: with collision_box, the block is that tall to walk into (a fence)
    bool collideBox = false;        // collision_box = true: it collides with only that box too (a bed is 9/16 high), not the whole cell
    glm::vec3 selMin{0.0f}, selMax{1.0f};
    bool holdsText = false;   // players may write on it (signs): `text = true`, or a sign pattern
    bool hasGravity = false; // Enabled for falling blocks like sand and gravel
    bool platform = false;       // platform = true: solid only to feet already on top of it, and not while sneaking (scaffolding, a ladder top)
    float bounce = 0.0f;         // bounce = 0.8: what lands on it springs back with that much of its speed (sneaking: none)
    float speedFactor = 1.0f;    // speed_factor = 0.4: walking on it is that much of the usual speed (mud, honey)
    float jumpFactor = 1.0f;     // jump_factor = 0.4: and jumping off it is that much of the usual push
    float wallSlide = 0.0f;      // wall_slide = 1.0: pressed against its side you slide down no faster than this (blocks/s)
    bool hazard = false;         // hazard = true: hurts to stand on or in; mobs find their way around it
    float slipperiness = 0.0f;   // slipperiness = 0.98 (ice): players keep sliding on it. 0 = an ordinary block
    bool in_creative = true; // Controls whether the block appears in the creative inventory menu
    std::string pattern = "cube"; // Controls rendering style (e.g. "cube", "plantlike", "door", "custom_model")
    // random_offset = true on a plantlike block: each one stands a little to one side, by its position
    bool randomOffset = false;
    // register_block's `rotation` (BlockShape.h): 0 none, 3 "axis" (logs: upright or lying along
    // X or Z). Kept in the block's metadata; set when it's placed.
    uint8_t rotation = 0;
    // Stairs join into corners with the stairs around them; `stairs_connect = false` stops it
    bool stairsConnect = true;
    // Slabs and stairs can hold water (Minecraft's waterlogging, BlockShape.h): register_block's
    // `waterloggable = false` stops it
    bool waterloggable = true;
    // `waterlog = true`: any other block can hold water the same way (a chest, a fence, a ladder): bit 7 of its metadata,
    // so whatever else the block keeps there must stay below 128. `always_wet = true`: it is always in water (a water plant).
    bool waterlog = false;
    bool alwaysWet = false;
    // current = 6 (or -3): water in this block carries what is in it up (or down) at about that many blocks a second
    float current = 0.0f;
    // pattern = "layers" (BlockShape.h): up to maxLayers thin layers on top of each other (snow); the metadata's bits 0-3 are
    // the count minus one, each layer is 1/maxLayers of a block high. layersSoft: you sink into it - the top layer has no
    // collision (so one layer doesn't stop you), like Minecraft's snow.
    uint8_t maxLayers = 8;
    bool layersSoft = true;

    // --- Survival digging (used when the game isn't in creative mode) ---
    float hardness = -2.0f;       // seconds to dig by hand; 0 = instant, -1 = unbreakable,
                                  // -2 = not set (guessed from the name, see blockHardness)
    std::string tool;             // tool type that digs it fastest: "pickaxe", "axe", "shovel"...
    bool needsTool = false;       // without that tool: slow, and drops nothing (stone, ores)
    bool dropsSet = false;        // false = drops itself
    std::string drops;            // item it drops when dug ("" = nothing)
    std::string pick;             // item pick block gives ("" = the block itself), e.g. crops -> seeds
    // --- Biome colour: -1 none, 0 grass colours, 1 foliage colours (register_block's
    //     biome_tint = "grass" | "foliage" | "water" | "none"; 2 = water colours). Replaces the tint colour where the
    //     block is tinted. ---
    int biomeTint = -1;
    // --- Random texture rotation (api/RandomRotation.h): bits 1 top, 2 bottom, 4 sides get a quarter turn chosen from the position ---
    uint8_t randomRotate = 0;

    // --- Sounds the engine plays by itself (the usual `sounds`): "" = none ---
    struct SoundSpec { std::string name; float gain = 1.0f; float pitch = 1.0f; };
    SoundSpec soundFootstep;      // walking on it (and landing)
    bool soundStepOver = false;   // sounds.over: a thin covering, heard together with the block under it
    SoundSpec soundDig;           // each hit while digging it
    SoundSpec soundDug;           // when it breaks
    SoundSpec soundPlace;         // when it's placed
    // --- Light (Light.h). register_block's light / light_color / light_absorb / light_filter ---
    bool lightSet = false;              // false = guessed from the name (torch, lava, glowstone...)
    uint8_t lightEmit[3] = {0, 0, 0};   // light it gives off, per colour (0..15 each)
    int lightAbsorb = -1;               // light lost per block passing through (at least 1; sunlight straight down loses only this; -1 = guess: water 1, leaves 1)
    float lightFilter[3] = {1.0f, 1.0f, 1.0f};   // colour let through (stained glass), 0..1 each
    bool filterSunlight = false;                  // register_block's filter_sunlight: sunlight takes light_filter's colour too
    // Looking through it tints what's behind (stained glass): a see-through block drawn a second
    // time as a colour filter. register_block's tint_view; on by default with a light_filter.
    bool tintView = false;
    // --- A tank (pattern "tank"): a see-through box with liquid inside, as full as its metadata
    //     says (0 = empty .. 16 = full). register_block's tank = { fluid, box, inset, stream } ---
    std::string tankFluid;                       // the block whose pictures fill it ("water", "lava"); "" = none
    float tankBox[6] = {0, 0, 0, 1, 1, 1};       // the outer box, in blocks (x0 y0 z0 x1 y1 z1)
    float tankInset = 1.0f / 16.0f;              // wall thickness: the liquid sits this far inside
    bool tankStream = false;                     // also a thin stream pouring out of its bottom (a spout)
    float tankFloor = -1.0f;                     // where the liquid starts (blocks, from the box bottom; < 0 = the inset)
    bool tankShell = true;                       // draw the box itself (false: only the liquid - a smeltery's insides)
    // Two liquids in layers (a smeltery): tankFluid at the bottom, this one on top. The metadata
    // then holds both heights, in 16ths of the block: low 4 bits = where the lower one ends (1..15),
    // high 4 bits = where the upper one ends, minus 1 (so 0..15 = 1..16).
    std::string tankFluid2;
    // --- A mirror (pattern "mirror", MirrorShape.h). register_block's mirror = true, or a table
    //     { tint = "#rrggbb", clarity = 0..1, glass = "#rrggbb" } ---
    glm::vec3 mirrorTint = glm::vec3(1.0f);                 // the reflection multiplied by this (bronze, smoked glass)
    float mirrorClarity = 1.0f;                             // 1 = a clear reflection; less = misted, fading to the glass colour
    glm::vec3 mirrorGlass = glm::vec3(0.62f, 0.67f, 0.72f); // the glass where nothing's reflected (far off, reflections off)
    // --- If this is a tool ---
    std::string toolType;         // "pickaxe", "axe", "shovel", "sword"... ("" = not a tool)
    float toolSpeed = 1.0f;       // how many times faster it digs blocks of its type

    // --- Inventory image ( inventory_image) ---
    // If set, the creative inventory and hotbar show this flat image instead of the
    // block's 3D cube / face texture. Used for tools and items (stick, hoe, scythe...).
    std::string inventoryImage = "";
    int inventoryLayer = -1;      // texture array layer of inventoryImage (-1 = none)
    int tintedLayer = -1;         // tinted_image: a greyscale picture for stacks with a colour of their own (ItemTint.h)
    int tintedOverlayLayer = -1;  // tinted_overlay: drawn over it in its own colours (a trim)
    bool placeable = true;        // right-click puts it down as a block. Default: no inventory_image (an item); placeable = true/false overrides (iron bars have a flat picture and are placed)
    // draw_images = { "bow_pull_0.png", ... }, draw_time = 1.0: while this item is held with right-click (a bow being drawn)
    // the picture steps through these by how far the draw has got, in the hotbar, the hand and the dropped/third-person view.
    std::vector<int> drawLayers;
    float drawTime = 1.0f;

    // --- Custom 3D Model Support (.b3d files) ---
    std::string modelPath = "";
    std::vector<std::string> modelByMeta;   // model_by_meta: the model for each meta value ("" = modelPath); lets ONE block have many looks
    // Neighbour-aware models (fences, walls, wires, panes): `model` is the centre; one arm is drawn towards each side that has
    // a neighbour this block joins. connectsTo: block names, "solid" (any full opaque block) or labels other blocks carry in `joins`.
    std::vector<std::string> connectsTo;
    std::string joins;                       // the label this block carries for other blocks' connects_to
    // hand_aim: a flat item held upright along the arm, as something aimed (a bow), in a body's hand: the picture turned by
    // handTurn degrees, its handGrip point (picture units from the middle, -0.5..0.5) in the fist
    // item_display: where a 3D item (item_model) sits in a hand, in place of a block's usual pose: moved (translate),
    // turned (degrees: pitch, yaw, roll) and `scale` big (its longest side). Written for the right hand; the left mirrors it.
    struct HandDisplay { bool set = false; float t[3] = { 0, 0, 0 }, r[3] = { 0, 0, 0 }, s = 1.0f; };
    HandDisplay displayFirst, displayThird, displayRaised;      // first_person, third_person, third_person_raised
    bool handAim = false;
    float handTurn = 0.0f, handSize = 0.7f, handGripX = 0.0f, handGripY = 0.0f;
    bool creativeDig = true;                 // creative_dig = false: held in the hand, it digs nothing in creative (a sword)
    bool joinsSidesOnly = false;             // joins_sides_only: a neighbour may only join at this block's left and right (a gate)
    bool selectionArms = false;              // selection_arms: the outline and what you aim at take in the arms it has grown
    std::string connectModel;                // one arm, written pointing north (-z); turned for east / south / west / up / down
    std::string connectModels[6];            // an arm of its own per side: north east south west up down ("" = connect_model)
    std::string centerModels[16];            // the centre model for each combination of joined sides (bit 1 north, 2 east, 4 south, 8 west); "" = model
    // connect_steps: the block also joins a neighbour one step UP or DOWN on a side (a wire that climbs a stair, like redstone).
    // Up: the neighbour at (side, y+1) joins and the cell above this block is not a full solid block. Down: the neighbour at (side, y-1)
    // joins and the cell beside this block (same height) is not a full solid block. connect_step_model is drawn too for an UP step
    // (the climbing piece on the neighbour's wall, written pointing north, 16 pixels tall); the arm itself is the ordinary arm.
    bool connectSteps = false;
    std::string connectStepModel;
    // update_diagonals: this block also hears about changes in the 8 cells one step up/down on its four sides (where a wire that
    // climbs a step meets its partner). It gets on_state_change / on_neighbor_change with info.diagonal = true and info.side = "diagonal".
    bool updateDiagonals = false;
    bool connectHideBetween = false;        // connect_hide_between: no end faces where one of these sits on another (panes, bars)
    bool connects() const { return !connectsTo.empty(); }
    std::string modelTexture = "";    // model_texture: the picture on `model` (else <block name>.png)
    std::string itemModelPath = "";   // item_model: what the hotbar, inventory and hand show instead of `model` (a whole bed, not its foot)
    std::shared_ptr<AnimatedModel> cachedModel = nullptr;

    // Node Sizing & Bounding Boxes
    BoundingBox collisionBox;
    BoundingBox selectionBox;
    // Weather: does rain/snow fall through this block? "block" (the default: it stops precipitation, so there is none
    // underneath) or "pass" (a grating, an open skylight: it falls through). Set with weather = "pass" in the definition.
    bool weatherPass = false;

    // Door specific extension struct
    DoorProperty doorProps;
};

// Keep an alias if other files expect BlockType
using BlockType = BlockProperty;


// What the right button is holding right now (set each frame by the game loop): the item name and for how long.
inline std::string g_HeldPullItem;
inline float g_HeldPullSeconds = 0.0f;
// engine.set_item_picture(item, other): this player's game shows `item` with another item's picture (a rod with its
// line out, a horn being blown). Item name -> picture layer. Off while someone else's hand is being drawn.
inline std::unordered_map<std::string, int> g_ItemPictureSwap;
inline bool g_NoPictureSwap = false;
// The picture layer to draw for an item: its inventory image, or while it is being drawn, the matching draw stage.
inline int pictureLayerOf(const BlockProperty& p) {
    if (!p.drawLayers.empty() && g_HeldPullSeconds > 0.02f && g_HeldPullItem == p.name) {
        const float f = std::min(1.0f, g_HeldPullSeconds / (p.drawTime > 0.05f ? p.drawTime : 1.0f));
        const int n = static_cast<int>(p.drawLayers.size());
        return p.drawLayers[std::min(n - 1, static_cast<int>(f * n))];
    }
    if (!g_NoPictureSwap && !g_ItemPictureSwap.empty()) {
        const auto it = g_ItemPictureSwap.find(p.name);
        if (it != g_ItemPictureSwap.end()) return it->second;
    }
    return p.inventoryLayer;
}

#endif // TYPES_H
