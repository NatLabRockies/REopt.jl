# REopt®, Copyright (c) Alliance for Energy Innovation, LLC. See also https://github.com/NatLabRockies/REopt.jl/blob/master/LICENSE.
struct MPCScenario <: AbstractScenario
    settings::Settings
    pvs::Array{MPCPV, 1}
    storage::Storage
    electric_tariff::MPCElectricTariff
    electric_load::MPCElectricLoad
    electric_utility::ElectricUtility
    financial::MPCFinancial
    generator::MPCGenerator
    cooling_load::MPCCoolingLoad
    space_heating_load::MPCSpaceHeatingLoad
    dhw_load::MPCDomesticHotWaterLoad
    process_heat_load::MPCProcessHeatLoad
    node::Int
    chps::Array{CHP, 1}  # Empty array for MPC scenarios (no CHP modeled)
end


"""
    MPCScenario(d::Dict)

Method for creating the MPCScenario struct:
```julia
    struct MPCScenario <: AbstractScenario
        settings::Settings
        pvs::Array{MPCPV, 1}
        storage::Storage
        electric_tariff::MPCElectricTariff
        electric_load::MPCElectricLoad
        electric_utility::ElectricUtility
        financial::MPCFinancial
        generator::MPCGenerator
        cooling_load::MPCCoolingLoad
        space_heating_load::MPCSpaceHeatingLoad
        dhw_load::MPCDomesticHotWaterLoad
        process_heat_load::MPCProcessHeatLoad
        node::Int
        chps::Array{CHP, 1}
    end
```

The Dict `d` must have at a minimum the keys:
    - "ElectricLoad"
    - "ElectricTariff"

Other options include:
    - "PV", which can contain a Dict or Dict[]
    - "ElectricStorage"
    - "Generator"
    - "ElectricUtility"
    - "Settings"
    - "Financial"

# TODO: Is this the best place for this message? 
Grid import/export limits are set with `ElectricUtility` inputs `grid_import_limit_kw` and `grid_export_limit_kw`,
which can be a scalar or a vector with length equal to `length(ElectricLoad.loads_kw)`.
"""
function MPCScenario(d::Dict)
    if haskey(d, "Settings")
        settings = Settings(;dictkeys_tosymbols(d["Settings"])...)
    else
        settings = Settings()
    end
    
    pvs = MPCPV[]
    if haskey(d, "PV")
        if typeof(d["PV"]) <: AbstractArray
            for (i, pv) in enumerate(d["PV"])
                if !(haskey(pv, "name"))
                    pv["name"] = string("PV", i)
                end
                push!(pvs, MPCPV(;dictkeys_tosymbols(pv)...))
            end
        elseif typeof(d["PV"]) <: AbstractDict
            push!(pvs, MPCPV(;dictkeys_tosymbols(d["PV"])...))
        else
            throw(@error("PV input must be Dict or Dict[]."))
        end
    end

    if haskey(d, "Financial")
        financial = MPCFinancial(; dictkeys_tosymbols(d["Financial"])...)
    else
        financial = MPCFinancial()
    end

    electric_load = MPCElectricLoad(; dictkeys_tosymbols(d["ElectricLoad"])...)

    # TODO: Remove after some time, maybe Dec 2027?
    if haskey(d, "Limits")
        throw(@error("MPC input Limits has been removed. Use ElectricUtility inputs grid_import_limit_kw and grid_export_limit_kw instead."))
    end

    if haskey(d, "ElectricUtility")
        eu_dict = dictkeys_tosymbols(d["ElectricUtility"])
        n_time_steps = length(electric_load.loads_kw)
        for k in (:grid_import_limit_kw, :grid_export_limit_kw)
            if haskey(eu_dict, k)
                if eu_dict[k] isa Real
                    eu_dict[k] = fill(eu_dict[k], n_time_steps)
                elseif !isempty(eu_dict[k]) && length(eu_dict[k]) != n_time_steps
                    throw(@error("ElectricUtility input $(k) must be a scalar or have the same length as ElectricLoad loads_kw ($(n_time_steps)); got length $(length(eu_dict[k]))."))
                end
            end
        end
        electric_utility = ElectricUtility(; eu_dict...)
    else
        electric_utility = ElectricUtility()
    end

    if haskey(d, "ElectricStorage")
        # only modeling electrochemical storage so far
        storage_dict = Dict(dictkeys_tosymbols(d["ElectricStorage"]))
    else
        storage_dict = Dict(:size_kw => 0.0, :size_kwh => 0.0)
    end
    storage = Storage(Dict{String, AbstractStorage}("ElectricStorage" => MPCElectricStorage(; storage_dict...)))

    electric_tariff = MPCElectricTariff(d["ElectricTariff"]; net_metering = electric_utility.net_metering_limit_kw > 0)

    if haskey(d, "Generator")
        generator = MPCGenerator(; dictkeys_tosymbols(d["Generator"])...)
    else
        generator = MPCGenerator(; size_kw=0)
    end

    # Placeholder/dummy cooling and space heating loads set to zeros
    cooling_load = MPCCoolingLoad(; loads_kw_thermal = zeros(length(electric_load.loads_kw)), cop=1.0)
    space_heating_load = MPCSpaceHeatingLoad(; loads_kw = zeros(length(electric_load.loads_kw)))
    dhw_load = MPCDomesticHotWaterLoad(; loads_kw = zeros(length(electric_load.loads_kw)))
    process_heat_load = MPCProcessHeatLoad(; loads_kw = zeros(length(electric_load.loads_kw)))

    if haskey(d, "node")
        node = d["node"]
    else
        node = 1
    end

    return MPCScenario(
        settings,
        pvs, 
        storage, 
        electric_tariff, 
        electric_load, 
        electric_utility, 
        financial,
        generator,
        cooling_load,
        space_heating_load,
        dhw_load,
        process_heat_load,
        node,
        CHP[]  # Empty array - no CHP in MPC scenarios
    )
end
