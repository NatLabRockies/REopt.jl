# REopt®, Copyright (c) Alliance for Energy Innovation, LLC. See also https://github.com/NatLabRockies/REopt.jl/blob/master/LICENSE.
"""
`CHP` results keys:
- `size_kw` Power capacity size of the CHP system [kW]
- `size_supplemental_firing_mmbtu_per_hour` Incremental thermal capacity of the CHP supplementary firing system [MMBtu/hr]
- `size_supplementary_firing_ratio` Ratio of total fired thermal capacity (unfired + supplementary firing) to unfired CHP thermal capacity at full load [-]
- `annual_supplementary_firing_thermal_production_mmbtu` Supplementary firing thermal energy produced in a year [MMBtu]
- `annual_fuel_consumption_mmbtu` Fuel consumed in a year [MMBtu]
- `annual_electric_production_kwh` Electric energy produced in a year [kWh]
- `annual_thermal_production_mmbtu` Thermal energy produced in a year (not including curtailed thermal) [MMBtu]
- `annual_thermal_curtailed_mmbtu` Thermal energy curtailed in a year [MMBtu]
- `electric_production_series_kw` Electric power production time-series array [kW]
- `electric_to_grid_series_kw` Electric power exported time-series array [kW]
- `electric_to_storage_series_kw` Electric power to charge the battery storage time-series array [kW]
- `electric_to_load_series_kw` Electric power to serve the electric load time-series array [kW]
- `thermal_to_storage_series_mmbtu_per_hour` Thermal power to TES (HotThermalStorage) time-series array [MMBtu/hr]
- `thermal_curtailed_series_mmbtu_per_hour` Thermal power wasted/unused/vented time-series array [MMBtu/hr]
- `thermal_to_steamturbine_series_mmbtu_per_hour` Thermal (steam) power to steam turbine time-series array [MMBtu/hr]
- `thermal_to_load_series_mmbtu_per_hour` Thermal power to serve the heating load time-series array \\[MMBtu/hr\\] (superset of "to_absorption_chiller", "to_space_heating_load", "to_dhw_load", and "to_process_heat_load")
- `thermal_to_absorption_chiller_series_mmbtu_per_hour` Thermal power to serve absorption chiller load [MMBtu/hr]
- `thermal_to_dhw_load_series_mmbtu_per_hour` Thermal power to serve domestic hot water load [MMBtu/hr]
- `thermal_to_space_heating_load_series_mmbtu_per_hour` Thermal power to serve space heating load [MMBtu/hr]
- `thermal_to_process_heat_load_series_mmbtu_per_hour` Thermal power to serve process heat load [MMBtu/hr]
- `year_one_fuel_cost_before_tax` Cost of fuel consumed by the CHP system in year one, before tax [\$]
- `year_one_fuel_cost_after_tax` Cost of fuel consumed by the CHP system in year one, after tax
- `lifecycle_fuel_cost_after_tax` Present value of cost of fuel consumed by the CHP system, after tax [\$]
- `year_one_standby_cost_before_tax` CHP standby charges in year one, before tax [\$]
- `year_one_standby_cost_after_tax` CHP standby charges in year one, after tax
- `lifecycle_standby_cost_after_tax` Present value of all CHP standby charges, after tax.
- `thermal_production_series_mmbtu_per_hour`
- `initial_capital_costs` Initial capital costs of the CHP system, before incentives, including `gas_interconnection_cost` [\$]
- `gas_interconnection_cost` One-time gas interconnection cost, before incentives [\$]. It is shared by all CHPs, so with multiple CHPs it is reported only for the first CHP (0.0 for the others) and is 0.0 if no new CHP capacity is purchased
- `annual_fuel2_consumption_mmbtu` Fuel 2 consumed in a year [MMBtu] (dual-fuel CHPs only; `annual_fuel_consumption_mmbtu` is the combined fuel 1 + fuel 2 total, same as for a single-fuel CHP — fuel 1's own consumption is that total minus this field). With a long-term fuel switch it is 0.0, since year one burns fuel 1, unless `fuel2_switch_start_year` is 1, when it is the total
- `pwf_fuel` Present worth factor for the CHP fuel cost: the annuity over the analysis period at the CHP fuel cost escalation rate and the offtaker discount rate. With a long-term fuel switch (`fuel2_switch_start_year`), it covers only the years before the switch
- `pwf_fuel2` Present worth factor for the fuel 2 cost (dual-fuel CHPs only): the annuity at the fuel 2 cost escalation rate and the offtaker discount rate. With a long-term fuel switch, it covers only the years from `fuel2_switch_start_year` on (0.0 if that is beyond the analysis period)
- `year_one_fuel2_cost_before_tax`/`_after_tax` Year-one fuel 2 cost (dual-fuel CHPs only; `year_one_fuel_cost_before_tax`/`_after_tax` remain the combined fuel 1 + fuel 2 total). With a long-term fuel switch, fuel 2 is not used in year one, so this is the hypothetical year-one cost of fuel 2 (its input, today's-dollars price applied to the year-one dispatch) and `year_one_fuel_cost_before_tax`/`_after_tax` are fuel 1 only
- `lifecycle_fuel2_cost_after_tax` Present value of fuel 2 cost, after tax (dual-fuel CHPs only; `lifecycle_fuel_cost_after_tax` remains the combined fuel 1 + fuel 2 total)
!!! note "'Series' and 'Annual' energy outputs are average annual"
	REopt performs load balances using average annual production values for technologies that include degradation. 
	Therefore, all timeseries (`_series`) and `annual_` results should be interpretted as energy outputs averaged over the analysis period. 

"""
function add_chp_results(m::JuMP.AbstractModel, p::REoptInputs, d::Dict; _n="")
	# Adds the `CHP` results to the dictionary passed back from `run_reopt` using the solved model `m` and the `REoptInputs` for node `_n`.
	# Note: the node number is an empty string if evaluating a single `Site`.
    
    # Add each CHP's results using its name as the key
    for chp_name in p.techs.chp
        r = get_chp_results_for_tech(m, p, chp_name, _n)
        d[chp_name] = r
    end
    nothing
end

function get_chp_results_for_tech(m::JuMP.AbstractModel, p::REoptInputs, chp_name::String, _n::String)
    r = Dict{String, Any}()
    
    # Find the CHP object for this name
    chp_idx = findfirst(chp -> chp.name == chp_name, p.s.chps)
    if isnothing(chp_idx)
        @warn "CHP named $chp_name not found in scenario"
        return r
    end
    chp = p.s.chps[chp_idx]
    
	r["size_kw"] = value(m[Symbol("dvSize"*_n)][chp_name])
    supplementary_firing_size_kwt = value(m[Symbol("dvSupplementaryFiringSize"*_n)][chp_name])
    r["size_supplemental_firing_mmbtu_per_hour"] = supplementary_firing_size_kwt / KWH_PER_MMBTU

    thermal_full_load_kwt_per_kwe = chp.thermal_efficiency_full_load / chp.electric_efficiency_full_load
    unfired_thermal_capacity_kwt = thermal_full_load_kwt_per_kwe * r["size_kw"]
    r["size_supplementary_firing_ratio"] = unfired_thermal_capacity_kwt > 1.0e-9 ?
        (unfired_thermal_capacity_kwt + supplementary_firing_size_kwt) / unfired_thermal_capacity_kwt : 0.0

    supplementary_firing_thermal_prod_kwh = p.hours_per_time_step *
        sum(value(m[Symbol("dvSupplementaryThermalProduction"*_n)][chp_name, ts]) for ts in p.time_steps)
    r["annual_supplementary_firing_thermal_production_mmbtu"] = round(supplementary_firing_thermal_prod_kwh / KWH_PER_MMBTU, digits=3)
	CHPFuelUsedKWH = sum(value(m[Symbol("dvFuelUsage"*_n)][chp_name, ts]) for ts in p.time_steps)
	r["annual_fuel_consumption_mmbtu"] = round(CHPFuelUsedKWH / KWH_PER_MMBTU, digits=3)
	Year1CHPElecProd = p.hours_per_time_step * sum(value(m[Symbol("dvRatedProduction"*_n)][chp_name,ts]) * p.production_factor[chp_name, ts]
			for ts in p.time_steps)
	r["annual_electric_production_kwh"] = round(Year1CHPElecProd, digits=3)
	
	CHPThermalProdKW = [
        sum(
            value(m[Symbol("dvHeatingProduction"*_n)][chp_name,q,ts]) -
            value(m[Symbol("dvProductionToWaste"*_n)][chp_name,q,ts])
            for q in p.heating_loads
        )
        for ts in p.time_steps
    ]

	r["thermal_production_series_mmbtu_per_hour"] = round.(CHPThermalProdKW / KWH_PER_MMBTU, digits=5)
	
	r["annual_thermal_production_mmbtu"] = round(p.hours_per_time_step * sum(r["thermal_production_series_mmbtu_per_hour"]), digits=3)

	CHPElecProdTotal = [value(m[Symbol("dvRatedProduction"*_n)][chp_name,ts]) * p.production_factor[chp_name, ts] for ts in p.time_steps]
	r["electric_production_series_kw"] = round.(CHPElecProdTotal, digits=3)
	# Electric dispatch breakdown
    if !isempty(p.s.electric_tariff.export_bins) && haskey(p.export_bins_by_tech, chp_name) && !isempty(p.export_bins_by_tech[chp_name])
        CHPtoGrid = [sum(value(m[Symbol("dvProductionToGrid"*_n)][chp_name,u,ts])
                for u in p.export_bins_by_tech[chp_name]) for ts in p.time_steps]
    else
        CHPtoGrid = zeros(length(p.time_steps))
    end
    r["electric_to_grid_series_kw"] = round.(CHPtoGrid, digits=3)
	if !isempty(p.s.storage.types.elec)
		CHPtoBatt = [value(m[Symbol("dvProductionToStorage"*_n)]["ElectricStorage",chp_name,ts]) for ts in p.time_steps]
	else
		CHPtoBatt = zeros(length(p.time_steps))
	end
	r["electric_to_storage_series_kw"] = round.(CHPtoBatt, digits=3)
	
	# Check if this specific CHP can curtail
	if chp.can_curtail
		CHPtoCurtail = [value(m[Symbol("dvCurtail"*_n)][chp_name,ts]) for ts in p.time_steps]
	else
		CHPtoCurtail = zeros(length(p.time_steps))
	end
	r["electric_curtailed_series_kw"] = round.(CHPtoCurtail, digits=3)
	
	CHPtoLoad = [value(m[Symbol("dvRatedProduction"*_n)][chp_name, ts]) * p.production_factor[chp_name, ts] * p.levelization_factor[chp_name] - CHPtoBatt[ts] - CHPtoGrid[ts] - CHPtoCurtail[ts] for ts in p.time_steps]
	r["electric_to_load_series_kw"] = round.(CHPtoLoad, digits=3)
	# Thermal dispatch breakdown
    if !isempty(p.s.storage.types.hot)
		CHPToHotTES = [sum(value(m[Symbol("dvHeatToStorage"*_n)][b, chp_name, q, ts]) for b in p.s.storage.types.hot, q in p.heating_loads) for ts in p.time_steps]
		CHPToHotTESByQuality = Dict(q => [sum(value(m[Symbol("dvHeatToStorage"*_n)][b, chp_name, q, ts]) for b in p.s.storage.types.hot) for ts in p.time_steps] for q in p.heating_loads)
	else 
		CHPToHotTES = zeros(length(p.time_steps))
		CHPToHotTESByQuality = Dict(q => zeros(length(p.time_steps)) for q in p.heating_loads)
	end
	r["thermal_to_storage_series_mmbtu_per_hour"] = round.(CHPToHotTES / KWH_PER_MMBTU, digits=5)
	CHPThermalToWasteKW = [sum(value(m[Symbol("dvProductionToWaste"*_n)][chp_name,q,ts]) for q in p.heating_loads) for ts in p.time_steps]
	CHPThermalToWasteByQualityKW = Dict(q => [value(m[Symbol("dvProductionToWaste"*_n)][chp_name,q,ts]) for ts in p.time_steps] for q in p.heating_loads)
	r["thermal_curtailed_series_mmbtu_per_hour"] = round.(CHPThermalToWasteKW / KWH_PER_MMBTU, digits=5)
    r["annual_thermal_curtailed_mmbtu"] = round(p.hours_per_time_step * sum(CHPThermalToWasteKW) / KWH_PER_MMBTU, digits=3)
    if !isempty(p.techs.steam_turbine) && chp.can_supply_steam_turbine
        CHPToSteamTurbineKW = [sum(value(m[Symbol("dvThermalToSteamTurbine"*_n)][chp_name,q,ts]) for q in p.heating_loads) for ts in p.time_steps]
		CHPToSteamTurbineByQualityKW = Dict(q => [value(m[Symbol("dvThermalToSteamTurbine"*_n)][chp_name,q,ts]) for ts in p.time_steps] for q in p.heating_loads)
	else
        CHPToSteamTurbineKW = zeros(length(p.time_steps))
		CHPToSteamTurbineByQualityKW = Dict(q => zeros(length(p.time_steps)) for q in p.heating_loads)
    end	
    r["thermal_to_steamturbine_series_mmbtu_per_hour"] = round.(CHPToSteamTurbineKW / KWH_PER_MMBTU, digits=5)
	if "AbsorptionChiller" in p.techs.cooling
		CHPtoAbsorptionChillerKW = [sum(value(m[Symbol("dvHeatToAbsorptionChiller"*_n)][chp_name,q,ts]) for q in p.heating_loads) for ts in p.time_steps]
		CHPtoAbsorptionChillerByQualityKW = Dict(q => [value(m[Symbol("dvHeatToAbsorptionChiller"*_n)][chp_name,q,ts]) for ts in p.time_steps] for q in p.heating_loads)
	else
		CHPtoAbsorptionChillerKW = zeros(length(p.time_steps))
		CHPtoAbsorptionChillerByQualityKW = Dict(q => zeros(length(p.time_steps)) for q in p.heating_loads)
	end
	r["thermal_to_absorption_chiller_series_mmbtu_per_hour"] = round.(CHPtoAbsorptionChillerKW / KWH_PER_MMBTU, digits=5)
    CHPThermalToLoadKW = [sum(value(m[Symbol("dvHeatingProduction"*_n)][chp_name,q,ts]) for q in p.heating_loads) - CHPToHotTES[ts] - CHPToSteamTurbineKW[ts] - CHPThermalToWasteKW[ts] - CHPtoAbsorptionChillerKW[ts] for ts in p.time_steps]
    r["thermal_to_load_series_mmbtu_per_hour"] = round.(CHPThermalToLoadKW ./ KWH_PER_MMBTU, digits=5)
    
    if "DomesticHotWater" in p.heating_loads && chp.can_serve_dhw && sum(p.heating_loads_kw["DomesticHotWater"]) > 0.0
        CHPToDHWKW = [value(m[:dvHeatingProduction][chp_name,"DomesticHotWater",ts]) - CHPToHotTESByQuality["DomesticHotWater"][ts] - CHPToSteamTurbineByQualityKW["DomesticHotWater"][ts] - CHPThermalToWasteByQualityKW["DomesticHotWater"][ts] - CHPtoAbsorptionChillerByQualityKW["DomesticHotWater"][ts]
            for ts in p.time_steps]
    else
        CHPToDHWKW = zeros(length(p.time_steps))
    end
    r["thermal_to_dhw_load_series_mmbtu_per_hour"] = round.(max.(0.0, CHPToDHWKW ./ KWH_PER_MMBTU), digits=5)
    
    if "SpaceHeating" in p.heating_loads && chp.can_serve_space_heating && sum(p.heating_loads_kw["SpaceHeating"]) > 0.0
        CHPToSpaceHeatingKW = [value(m[:dvHeatingProduction][chp_name,"SpaceHeating",ts]) - CHPToHotTESByQuality["SpaceHeating"][ts] - CHPToSteamTurbineByQualityKW["SpaceHeating"][ts] - CHPThermalToWasteByQualityKW["SpaceHeating"][ts] - CHPtoAbsorptionChillerByQualityKW["SpaceHeating"][ts]
            for ts in p.time_steps]
    else
        CHPToSpaceHeatingKW = zeros(length(p.time_steps))
    end
    r["thermal_to_space_heating_load_series_mmbtu_per_hour"] = round.(max.(0.0, CHPToSpaceHeatingKW ./ KWH_PER_MMBTU), digits=5)
    
    if "ProcessHeat" in p.heating_loads && chp.can_serve_process_heat && sum(p.heating_loads_kw["ProcessHeat"]) > 0.0
        CHPToProcessHeatKW = [value(m[:dvHeatingProduction][chp_name,"ProcessHeat",ts]) - CHPToHotTESByQuality["ProcessHeat"][ts] - CHPToSteamTurbineByQualityKW["ProcessHeat"][ts] - CHPThermalToWasteByQualityKW["ProcessHeat"][ts] - CHPtoAbsorptionChillerByQualityKW["ProcessHeat"][ts]
            for ts in p.time_steps]
    else
        CHPToProcessHeatKW = zeros(length(p.time_steps))
    end
    r["thermal_to_process_heat_load_series_mmbtu_per_hour"] = round.(max.(0.0, CHPToProcessHeatKW ./ KWH_PER_MMBTU), digits=5)

	# Calculate individual CHP fuel cost (not the total across all CHPs). For dual-fuel CHPs this is the
	# combined fuel 1 + fuel 2 cost (fuel 1's own cost/consumption isn't separately reported below, since
	# it's just this combined total minus the fuel 2 fields — the same relationship as the single-fuel
	# case, where these fields already are fuel 1's value).
	fuel_cost = chp_fuel_cost_breakdown(m, p, chp_name)
	chp_fuel_cost_lifecycle = fuel_cost.lifecycle_fuel1 + fuel_cost.lifecycle_fuel2
	r["year_one_fuel_cost_before_tax"] = round(fuel_cost.yr1_fuel1 + fuel_cost.yr1_fuel2, digits=3)
	r["year_one_fuel_cost_after_tax"] = r["year_one_fuel_cost_before_tax"] * (1 - p.s.financial.offtaker_tax_rate_fraction)
	r["lifecycle_fuel_cost_after_tax"] = round(chp_fuel_cost_lifecycle * (1- p.s.financial.offtaker_tax_rate_fraction), digits=3)
	r["pwf_fuel"] = round(fuel_cost.pwf_fuel1, digits=4)

	is_dual_fuel = !isnothing(chp.fuel2_type)
	if is_dual_fuel
		# Capacity-limited: the fuel 2 share. Fuel switch in year 1: all of the fuel is fuel 2. Later switch: 0.0 (year one burns fuel 1)
		CHPFuelUsedKWH_2 = if chp_has_fuel_capacity_limit(chp)
			sum(value(m[Symbol("dvFuelUsageFuel2"*_n)][chp_name, ts]) for ts in p.time_steps)
		elseif chp.fuel2_switch_start_year == 1
			CHPFuelUsedKWH
		else
			0.0
		end
		r["annual_fuel2_consumption_mmbtu"] = round(CHPFuelUsedKWH_2 / KWH_PER_MMBTU, digits=3)
		# With the long-term fuel switch, fuel 2 isn't used until fuel2_switch_start_year, so this is the
		# hypothetical year-one cost of fuel 2 (its input price applied to the year-one dispatch), which is the basis
		# for escalating fuel 2's cost in the lifecycle cost and pro forma. Otherwise it is the real year-one cost.
		r["year_one_fuel2_cost_before_tax"] = round(fuel_cost.yr1_equivalent_fuel2, digits=3)
		r["year_one_fuel2_cost_after_tax"] = r["year_one_fuel2_cost_before_tax"] * (1 - p.s.financial.offtaker_tax_rate_fraction)
		r["lifecycle_fuel2_cost_after_tax"] = round(fuel_cost.lifecycle_fuel2 * (1 - p.s.financial.offtaker_tax_rate_fraction), digits=3)
		r["pwf_fuel2"] = round(fuel_cost.pwf_fuel2, digits=4)
	end

	#Standby charges and hourly O&M
	r["year_one_standby_cost_before_tax"] = round(chp.standby_rate_per_kw_per_month * 12 * value(m[Symbol("dvSize"*_n)][chp_name]), digits=0)
	r["year_one_standby_cost_after_tax"] = r["year_one_standby_cost_before_tax"] * (1 - p.s.financial.offtaker_tax_rate_fraction)
	r["lifecycle_standby_cost_after_tax"] = round(r["year_one_standby_cost_before_tax"] * p.pwf_e * (1 - p.s.financial.offtaker_tax_rate_fraction), digits=0)
	
	# Calculate individual CHP capital costs using purchased CHP capacity (excluding existing_kw)
	size_kw = value(m[Symbol("dvPurchaseSize"*_n)][chp_name])
    suppl_firing_size_kwt = value(m[Symbol("dvSupplementaryFiringSize"*_n)][chp_name])
	
	# Base CHP capital cost using generalized function
	capital_cost = get_tech_initial_capex(chp, size_kw)
	
	# Add supplementary firing capital cost
    capital_cost += chp.supplementary_firing_installed_cost_per_mmbtu_per_hour * (suppl_firing_size_kwt / KWH_PER_MMBTU)

    # The gas interconnection is shared by all CHPs, so its cost is reported only with the first CHP
    gas_interconnection_cost = 0.0
    if chp_name == p.techs.chp[1] && haskey(m, Symbol("binGasInterconnection"*_n)) &&
    		value(m[Symbol("binGasInterconnection"*_n)]) > 0.5
    	gas_interconnection_cost = maximum(c.interconnection_cost for c in p.s.chps)
    end
    capital_cost += gas_interconnection_cost
	
    r["gas_interconnection_cost"] = round(gas_interconnection_cost, digits=2)
	r["initial_capital_costs"] = round(capital_cost, digits=2)

    return r
end


"""
    organize_multiple_chp_results(p::REoptInputs, d::Dict)

The last step in results processing: if more than one CHP was modeled then move their results from the top
level keys (that use each CHP.name) to an array of results with "CHP" as the top key in the results dict `d`.
"""
function organize_multiple_chp_results(p::REoptInputs, d::Dict)
    if length(p.techs.chp) == 1 && p.techs.chp[1] == "CHP"
        return nothing
    end
    chps = Dict[]
    for chpname in p.techs.chp
        d[chpname]["name"] = chpname  # add name to results dict to distinguish each CHP
        push!(chps, d[chpname])
        delete!(d, chpname)
    end
    d["CHP"] = chps
    nothing
end
