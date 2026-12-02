# Source after synthesis, then call constrain_hud_cdc with the hud_overlay
# instance path, or without an argument when hud_overlay is the top.
proc constrain_hud_cdc {{instance ""}} {
    set prefix ""
    if {$instance ne ""} {set prefix "${instance}/"}
    set rx_first [get_pins -quiet [format {%srequest_sync_reg[0]/D} $prefix]]
    set tx_first [get_pins -quiet [format {%sack_sync_reg[0]/D} $prefix]]
    set launch [get_cells -hierarchical -quiet -filter "NAME =~ ${prefix}held_reg* && REF_NAME =~ FD*"]
    set capture [get_cells -hierarchical -quiet -filter "NAME =~ ${prefix}ingress_reg* && REF_NAME =~ FD*"]
    if {[llength $rx_first] != 1 || [llength $tx_first] != 1 ||
        ![llength $launch] || ![llength $capture]} {
        error "HUD CDC endpoints not found for '${instance}'; check the post-synthesis hierarchy"
    }
    # First-stage toggle samplers are asynchronous. Their second stages remain timed.
    set_false_path -to $rx_first
    set_false_path -to $tx_first
    # Request has two pixel synchronizer stages. Keep the parallel word within one
    # 100 MHz system-clock period; it remains held until acknowledgement.
    set_max_delay -datapath_only 10.000 -from $launch -to $capture
    set_bus_skew 10.000 -from $launch -to $capture
}
