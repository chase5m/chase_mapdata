ChaseMapdata = {
    -- Leave this on. Mapdata starts the matching patch when two of our maps share GTA files.
    -- Off means report only. You then start the patches yourself.
    AutoPatches = true,

    -- Leave this on. Mapdata looks for other maps that use the same GTA files as ours,
    -- names them in the server console and clears leftover GTA props on our own sites.
    FindClashes = true,

    -- Wait for the server to finish starting your resources before checking.
    -- Default 2500 milliseconds. Choose 250 to 30000.
    SettleMs = 2500,

    -- Switch one off only if another resource already controls it.
    World = {
        Ipls = true,        -- Load or hide parts of the GTA map that our maps ask for.
        EntitySets = true,  -- Apply interior options when a player is nearby.
        Scenarios = true    -- Keep ambient peds and vehicles out of our maps.
    },

    -- Optional. Exact folder names of patches Mapdata should leave alone.
    -- Example: ['chase_zzpatch_marina_pier'] = true,
    ManualPatches = {},

    -- Turn on to print every map, patch and note after each change.
    Verbose = false
}
