# REopt®, Copyright (c) Alliance for Sustainable Energy, LLC. See also https://github.com/NREL/REopt.jl/blob/master/LICENSE.

const WATER_DENSITY_KG_PER_CUBIC_METERS = 998
const GRAVITATIONAL_CONSTANT_METERS_PER_SQUARED_SECONDS = 9.81

# kW of turbine electric output per cubic meter per second of water flow, for the "average_efficiency" representation.
# The "1 - (i/10000)" factor is for turbine prioritization. Used by the normal and the outage (microgrid) constraints.
function water_turbine_kw_per_cubic_meter_per_second(p, i::Int)
	wp = p.s.water_power
	return 0.001 * WATER_DENSITY_KG_PER_CUBIC_METERS * GRAVITATIONAL_CONSTANT_METERS_PER_SQUARED_SECONDS *
		wp.turbine_average_efficiency_fraction * (wp.turbine_head_meters - wp.turbine_head_loss_meters) * (1 - (i/10000))
end

# kW of pump electric input per cubic meter per second of pumped water flow, for the "average_efficiency" representation.
# The "1 - (i/1000)" factor is for pump prioritization. Used by the normal and the outage (microgrid) constraints.
function water_pump_kw_per_cubic_meter_per_second(p, i::Int)
	wp = p.s.water_power
	return 0.001 * WATER_DENSITY_KG_PER_CUBIC_METERS * GRAVITATIONAL_CONSTANT_METERS_PER_SQUARED_SECONDS *
		wp.pump_average_efficiency_fraction * (wp.pump_head_meters + wp.pump_head_loss_meters) * (1 - (i/1000))
end

function add_water_power_storage_constraints(m,p; _n="")
	@info "Adding constraints for water_power"
	
	if p.s.water_power.water_power_mathematical_representation == "average_efficiency" # This is a simplified constraint that uses an average conversion for water flow and kW output
		@info "Adding water_power power output constraint using the average power conversion"

		for (t_i, t) in enumerate(p.techs.water_power_turbines)
			@constraint(m, [ts in p.time_steps],
					m[Symbol("dvRatedProduction"*_n)][t,ts] == water_turbine_kw_per_cubic_meter_per_second(p, t_i) * m[Symbol("dvWaterOutFlow"*_n)][t,ts]
						)
		end

	#TODO: add other formuations
	#elseif p.s.water_power.water_power_mathematical_representation == "" 
			
	#elseif p.s.water_power.water_power_mathematical_representation == ""
		
	else 
		error("Invalid input for the water_power_mathematical_representation field")
	end

	# Create variable for the upstream reservoir capacity

	dv = "dvUpstreamReservoirCapacity"*_n
	m[Symbol(dv)] = @variable(m, base_name=dv)
	@constraint(m, p.s.upstream_reservoir.minimum_capacity_cubic_meters <= m[Symbol(dv)] <= p.s.upstream_reservoir.maximum_capacity_cubic_meters)
	
	# The upstream reservoir water volume must be between the max and min levels
	@constraint(m, [ts in p.time_steps],
		m[Symbol("dvWaterVolume"*_n)][ts] <= p.s.upstream_reservoir.maximum_volume_fraction * m[Symbol("dvUpstreamReservoirCapacity"*_n)]
				)
	@constraint(m, [ts in p.time_steps],
		m[Symbol("dvWaterVolume"*_n)][ts] >= p.s.upstream_reservoir.minimum_volume_fraction * m[Symbol("dvUpstreamReservoirCapacity"*_n)] 
				)
	
	# Water flow rate from all turbines combined is above the required minimum water flow
	@constraint(m, [ts in p.time_steps],
		 sum(m[Symbol("dvWaterOutFlow"*_n)][t, ts] for t in p.techs.water_power_turbines) + m[Symbol("dvSpillwayWaterFlow"*_n)][ts] >= p.s.water_power.minimum_water_flow_total_of_all_turbines_and_spillway_cubic_meters_per_second   
				)
	
	# Each turbine must meet the minimum water flow requirement of an individual turbine, if it is on
	@constraint(m, [t in p.techs.water_power_turbines, ts in p.time_steps], 
			m[Symbol("dvWaterOutFlow"*_n)][t, ts] >=  m[Symbol("binTurbineActive"*_n)][t,ts]*p.s.water_power.minimum_water_flow_per_turbine_if_operating_cubic_meters_per_second  
				)
	
	# Each turbine must operate under the maximum water flow requirement of an individual turbine
	@constraint(m, [t in p.techs.water_power_turbines, ts in p.time_steps], 
			m[Symbol("dvWaterOutFlow"*_n)][t, ts] <=  p.s.water_power.maximum_water_flow_per_turbine_cubic_meters_per_second  
				)

	# Upstream Reservoir: The total water volume changes based on the water flow rates
	final_time_step = Int(p.s.settings.time_steps_per_hour * 8760)
		
	@constraint(m, [ts in p.time_steps], 
					m[Symbol("dvWaterVolumeChange"*_n)][ts] == p.s.upstream_reservoir.tributary_water_inflow_cubic_meter_per_second[ts] - m[Symbol("dvSpillwayWaterFlow"*_n)][ts] - sum(m[Symbol("dvWaterOutFlow"*_n)][t,ts] for t in p.techs.water_power_turbines) + sum(m[Symbol("dvPumpedWaterFlow"*_n)][t,ts] for t in p.techs.water_power_pumps)
				)
	
	@constraint(m, [ts in p.time_steps[1]], 
					m[Symbol("dvWaterVolume"*_n)][ts] == 
					(p.s.upstream_reservoir.initial_reservoir_volume_fraction * m[Symbol("dvUpstreamReservoirCapacity"*_n)])  
					+ ((3600/p.s.settings.time_steps_per_hour) * m[Symbol("dvWaterVolumeChange"*_n)][ts])   # The (3600/p.s.settings.time_steps_per_hour) converts from m^3 per second, to m^3 per timestep
				)

	@constraint(m, [ts in p.time_steps[2:final_time_step]], 
					m[Symbol("dvWaterVolume"*_n)][ts] == 
					m[Symbol("dvWaterVolume"*_n)][ts-1]  
					+ ((3600/p.s.settings.time_steps_per_hour) * m[Symbol("dvWaterVolumeChange"*_n)][ts])   # The (3600/p.s.settings.time_steps_per_hour) converts from m^3 per second, to m^3 per timestep
				)
		
	# Upstream Reservoir: Total water volume must be the same in the beginning and the end
	@constraint(m, m[Symbol("dvWaterVolume"*_n)][1] == m[Symbol("dvWaterVolume"*_n)][maximum(p.time_steps)])
		
	# Limit power output from the water_power turbines:
	@constraint(m, [ts in p.time_steps, t in p.techs.water_power_turbines], m[Symbol("dvRatedProduction"*_n)][t,ts] <= m[Symbol("TurbinePowerGenerationMaximum"*_n)][t,ts]) 
	
	# Method for linearizing the product of a binary variable and a continuous variable:
	@constraint(m, [ts in p.time_steps, t in p.techs.water_power_turbines], m[Symbol("TurbinePowerGenerationMaximum"*_n)][t,ts] <= m[Symbol("binTurbineActive"*_n)][t,ts] * 1000000)
	@constraint(m, [ts in p.time_steps, t in p.techs.water_power_turbines], m[Symbol("TurbinePowerGenerationMaximum"*_n)][t,ts] <= m[Symbol("turbine_power_rating"*_n)][t])
	@constraint(m, [ts in p.time_steps, t in p.techs.water_power_turbines], m[Symbol("TurbinePowerGenerationMaximum"*_n)][t,ts] >= m[Symbol("turbine_power_rating"*_n)][t] - (1000000*(1-m[Symbol("binTurbineActive"*_n)][t,ts])))
	@constraint(m, [ts in p.time_steps, t in p.techs.water_power_turbines], m[Symbol("TurbinePowerGenerationMaximum"*_n)][t,ts] >= 0)

	# Limit the water flow through the spillway, if a value was input
	if !isnothing(p.s.water_power.spillway_maximum_flow_cubic_meters_per_second)
		@constraint(m, [ts in p.time_steps], m[Symbol("dvSpillwayWaterFlow"*_n)][ts] <= p.s.water_power.spillway_maximum_flow_cubic_meters_per_second)
	end 

	# Set the dvSize for the turbines
	@constraint(m, [t in p.techs.water_power_turbines],
		m[Symbol("dvSize"*_n)][t] == m[Symbol("turbine_power_rating"*_n)][t]
	)

	# Model a downstream reservoir
	if "downstream_reservoir" in p.s.water_storage
				
		final_time_step = Int(p.s.settings.time_steps_per_hour * 8760)
		
		@constraint(m, [ts in p.time_steps], 
						m[Symbol("dvDownstreamReservoirNetWaterFlow"*_n)][ts] == p.s.downstream_reservoir.tributary_water_inflow_cubic_meter_per_second[ts] + m[Symbol("dvSpillwayWaterFlow"*_n)][ts] + sum(m[Symbol("dvWaterOutFlow"*_n)][t,ts] for t in p.techs.water_power_turbines) - sum(m[Symbol("dvPumpedWaterFlow"*_n)][t,ts] for t in p.techs.water_power_pumps) - m[Symbol("dvDownstreamReservoirWaterOutflow"*_n)][ts]
					)
		
		# Downstream Reservoir: The total water volume changes based on the water flow rates
		@constraint(m, [ts in p.time_steps[1]], 
						m[Symbol("dvDownstreamReservoirWaterVolume"*_n)][ts] == 
						(p.s.downstream_reservoir.initial_reservoir_volume_fraction * m[Symbol("dvDownstreamReservoirCapacity"*_n)]) + 
						((3600/p.s.settings.time_steps_per_hour)* (m[Symbol("dvDownstreamReservoirNetWaterFlow"*_n)][ts]))
		)

		@constraint(m, [ts in p.time_steps[2:final_time_step]], 
						m[Symbol("dvDownstreamReservoirWaterVolume"*_n)][ts] == 
						m[Symbol("dvDownstreamReservoirWaterVolume"*_n)][ts-1] + 
						((3600/p.s.settings.time_steps_per_hour)* (m[Symbol("dvDownstreamReservoirNetWaterFlow"*_n)][ts]))
		)
		
		# Downstream Reservoir: Total water volume must be the same in the beginning and the end
		@constraint(m, m[Symbol("dvDownstreamReservoirWaterVolume"*_n)][1] == m[Symbol("dvDownstreamReservoirWaterVolume"*_n)][maximum(p.time_steps)])

		# Downstream Reservoir: Minimum and maximum water volumes
		@constraint(m, [ts in p.time_steps], m[Symbol("dvDownstreamReservoirWaterVolume"*_n)][ts] >= p.s.downstream_reservoir.minimum_volume_fraction * m[Symbol("dvDownstreamReservoirCapacity"*_n)])
		@constraint(m, [ts in p.time_steps], m[Symbol("dvDownstreamReservoirWaterVolume"*_n)][ts] <= p.s.downstream_reservoir.maximum_volume_fraction * m[Symbol("dvDownstreamReservoirCapacity"*_n)])

		# Downstream Reservoir: constrain the optimized reservoir capacity
		@constraint(m, m[Symbol("dvDownstreamReservoirCapacity"*_n)] >= p.s.downstream_reservoir.minimum_capacity_cubic_meters) 
		@constraint(m, m[Symbol("dvDownstreamReservoirCapacity"*_n)] <= p.s.downstream_reservoir.maximum_capacity_cubic_meters)

		# Downstream Reservoir outflow: minimum and maximum flow rates
		@constraint(m, [ts in p.time_steps], 
						m[Symbol("dvDownstreamReservoirWaterOutflow"*_n)][ts] >= p.s.downstream_reservoir.minimum_outflow_cubic_meter_per_second 
			   		)
					
		@constraint(m, [ts in p.time_steps], 
					   m[Symbol("dvDownstreamReservoirWaterOutflow"*_n)][ts] <= p.s.downstream_reservoir.maximum_outflow_cubic_meter_per_second
					)
		
		# The pumps cannot act as power generators
		for pump in p.techs.water_power_pumps
			@constraint(m, [ts in p.time_steps], m[Symbol("dvRatedProduction"*_n)][pump,ts] == 0)
		end

		# Ensure that the turbines aren't on when the pumping is happening; binTurbineOrPump is 1 when the turbines are on; binTurbineOrPump is 0 when the pumps are operating
		@constraint(m, [ts in p.time_steps], sum(m[Symbol("binTurbineActive"*_n)][t,ts] for t in p.techs.water_power_turbines) <= p.s.water_power.number_of_turbines * m[Symbol("binTurbineOrPump"*_n)][ts] )
		
		@constraint(m, [ts in p.time_steps], sum(m[Symbol("binPumpingWaterActive"*_n)][t,ts] for t in p.techs.water_power_pumps) <= p.s.water_power.number_of_pumps * (1 - m[Symbol("binTurbineOrPump"*_n)][ts]))
		
		# Each pump must meet the minimum water flow requirement, if it is on
		@constraint(m, [t in p.techs.water_power_pumps, ts in p.time_steps], 
						m[Symbol("dvPumpedWaterFlow"*_n)][t, ts] >= m[Symbol("binPumpingWaterActive"*_n)][t,ts]*p.s.water_power.minimum_water_flow_per_pump_if_operating_cubic_meters_per_second
							)
	
		# Each pump must operate under the maximum water flow rate
		@constraint(m, [t in p.techs.water_power_pumps, ts in p.time_steps], 
						m[Symbol("dvPumpedWaterFlow"*_n)][t, ts] <= p.s.water_power.maximum_water_flow_cubic_meters_per_second_per_pump
							)

		# Set the dvSize for the pumps
		@constraint(m, [t in p.techs.water_power_pumps],
			m[Symbol("dvSize"*_n)][t] == m[Symbol("pump_power_rating"*_n)][t]
		)

		# Pump size constraints
		if p.s.water_power.are_pumps_reversible 
			@constraint(m, [t in p.techs.water_power_pumps], m[Symbol("pump_power_rating"*_n)][t] == p.s.water_power.pump_kw_to_turbine_kw_ratio_for_reversible_pumps *  m[Symbol("turbine_power_rating"*_n)][t])
		else
			@constraint(m, [t in p.techs.water_power_pumps], m[Symbol("pump_power_rating"*_n)][t] >= p.s.water_power.pump_min_kw)
			@constraint(m, [t in p.techs.water_power_pumps], m[Symbol("pump_power_rating"*_n)][t] <= p.s.water_power.pump_max_kw)
		end

		# The electric power input into each pump must be below the pump's electric power rating
		@constraint(m, [t in p.techs.water_power_pumps, ts in p.time_steps], m[Symbol("dvPumpPowerInput"*_n)][t, ts] <= m[Symbol("PumpPowerInputMaximum"*_n)][t, ts])
				
		# Method for linearizing the product of a binary variable and a continuous variable (PumpPowerInputMaximum * binPumpingWaterActive)
		@constraint(m, [ts in p.time_steps, t in p.techs.water_power_pumps], m[Symbol("PumpPowerInputMaximum"*_n)][t,ts] <= m[Symbol("binPumpingWaterActive"*_n)][t,ts] * 1000000)
		@constraint(m, [ts in p.time_steps, t in p.techs.water_power_pumps], m[Symbol("PumpPowerInputMaximum"*_n)][t,ts] <= m[Symbol("pump_power_rating"*_n)][t])
		@constraint(m, [ts in p.time_steps, t in p.techs.water_power_pumps], m[Symbol("PumpPowerInputMaximum"*_n)][t,ts] >= m[Symbol("pump_power_rating"*_n)][t] - (1000000*(1-m[Symbol("binPumpingWaterActive"*_n)][t,ts])))
		@constraint(m, [ts in p.time_steps, t in p.techs.water_power_pumps], m[Symbol("PumpPowerInputMaximum"*_n)][t,ts] >= 0)

		if p.s.water_power.water_power_mathematical_representation == "average_efficiency"
			# Conversion between pumped water flow rate and power input into the pump
			for t in 1:Int(length(p.techs.water_power_pumps))
				@constraint(m, [ts in p.time_steps], 
										m[Symbol("dvPumpPowerInput"*_n)][p.techs.water_power_pumps[t], ts] == water_pump_kw_per_cubic_meter_per_second(p, t) * m[Symbol("dvPumpedWaterFlow"*_n)][p.techs.water_power_pumps[t], ts]
							)
			end
		end
	else	
		@info("Preventing use of the water pump variables because there is no downstream reservoir")
		for t in p.techs.water_power_pumps
			for ts in p.time_steps
				fix(m[Symbol("dvPumpedWaterFlow"*_n)][t, ts], 0.0, force=true)
				fix(m[Symbol("dvPumpPowerInput"*_n)][t, ts], 0.0, force=true)
			end
		end				
	end

	# Create an array of binary variable names for turbine or turbine and pumps
	dvs = []
	if !isempty(p.techs.water_power_pumps)
		dvs = ["binTurbineActive"*_n,"binPumpingWaterActive"*_n]
	else
		dvs = ["binTurbineActive"*_n]
	end

	solvers_incompatible_with_indicator_constraints = ["HiGHS", "Cbc"]

	# Define the minimum operating time (in time steps) for the water_power turbine
	if (p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_individual_turbine > 1) || (p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_individual_pump > 1)
		@warn "Setting minimum_operating_time_steps_during_each_on_cycle_individual_turbine to greater than 1 requires an optimization solver that can handle indicator constraints."
		
		if p.s.settings.solver_name in solvers_incompatible_with_indicator_constraints
			error("A solver that can handle indicator constraints must be used if minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine is set to greater than 1")
		end

		for dv in dvs
			if dv == "binTurbineActive"*_n
				techs = p.techs.water_power_turbines
				min_operating_timesteps = p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_individual_turbine
			elseif dv == "binPumpingWaterActive"*_n
				techs = p.techs.water_power_pumps
				min_operating_timesteps = p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_individual_pump 
			else
				error("Error in applying the local maximum operating time constraint")
			end
			for t in techs, ts in 1:Int(length(p.time_steps)- min_operating_timesteps - 1 )
				@constraint(m, m[Symbol("indicator_min_operating_time"*_n)][t, ts, dv] =>  { sum(m[Symbol(dv)][t,ts+i] for i in 1:min_operating_timesteps) >= min_operating_timesteps} ) 
				@constraint(m, !m[Symbol("indicator_min_operating_time"*_n)][t, ts, dv] => { m[Symbol(dv)][t,ts+1] - m[Symbol(dv)][t,ts] <= 0  } )
			end
		end
	end
	
	# Define the minimum operating time for the maximum water flow (in time steps) for a water_power turbine
	if p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_peak_individual_turbine_output > 1
		@warn "Setting minimum_operating_time_steps_during_each_on_cycle_peak_individual_turbine_output to greater than 1 requires an optimization solver that can handle indicator constraints."
		
		if p.s.settings.solver_name in solvers_incompatible_with_indicator_constraints
			error("A solver that can handle indicator constraints must be used if minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine is set to greater than 1")
		end

		for dv in dvs
			if dv == "binTurbineActive"*_n
				variable = Symbol("dvWaterOutFlow"*_n)
				techs = p.techs.water_power_turbines
			elseif dv == "binPumpingWaterActive"*_n
				variable = Symbol("dvPumpedWaterFlow"*_n)
				techs = p.techs.water_power_pumps
			else
				error("Error in applying the local maximum operating time constraint")
			end
			for t in techs, ts in (2 + p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_peak_individual_turbine_output):Int(length(p.time_steps))
				for i in 1:p.s.water_power.minimum_operating_time_steps_during_each_on_cycle_peak_individual_turbine_output
					@constraint(m, m[Symbol("indicator_turn_down"*_n)][t, ts, dv] => {m[variable][t, ts-i] == m[variable][t,ts-i-1]})
				end
				@constraint(m, !m[Symbol("indicator_turn_down"*_n)][t, ts, dv] => { m[variable][t,ts] >= m[variable][t,ts-1]  })
			end
		end
	end

	if p.s.water_power.minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine > 1
		@warn "Setting minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine to greater than 1 requires an optimization solver that can handle indicator constraints."
		
		if p.s.settings.solver_name in solvers_incompatible_with_indicator_constraints
			error("A solver that can handle indicator constraints must be used if minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine is set to greater than 1")
		end
	
		for t in p.techs.water_power_turbines, ts in 1:Int(length(p.time_steps)- p.s.water_power.minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine - 1 )
			@constraint(m, m[Symbol("indicator_turbine_turn_off"*_n)][t, ts] =>  { sum(m[Symbol("binTurbineActive"*_n)][t,ts+i] for i in 1:p.s.water_power.minimum_turbine_off_time_steps_during_each_off_cycle_individual_turbine) <= 0 } ) 
			@constraint(m, !m[Symbol("indicator_turbine_turn_off"*_n)][t, ts] => { m[Symbol("binTurbineActive"*_n)][t,ts+1] - m[Symbol("binTurbineActive"*_n)][t,ts] >= 0  } )
		end
	end
	
end