--!strict
-- Data for every stage of the course.
-- Location: ReplicatedStorage > Shared > StageDefinitions (ModuleScript)
--
-- The CourseBuilder turns this data into parts, so you can add or change
-- stages here without touching Studio. Each bar entry means:
--   Gap   = studs forward from the previous bar (or from the start platform edge)
--   Rise  = studs up (+) or down (-) compared with the previous bar
--   Width = bar length (sideways). Narrower bars are harder to catch.
--
-- With base stats (no upgrades) a well-timed launch reaches about 14-21 studs,
-- depending on how high you swing. Later stages push past that, which is
-- what the Launch upgrade is for.

export type BarSpec = { Gap: number, Rise: number?, Width: number? }

export type StageSpec = {
	Name: string,
	Color: Color3, -- theme colour for platforms and bars
	FirstBarHeight: number, -- height of the first bar above the start platform
	Bars: { BarSpec },
	EndGap: number, -- studs from the last bar to the front edge of the finish platform
	EndDrop: number, -- how far below the last bar the finish platform top sits
}

local StageDefinitions: { StageSpec } = {
	{
		Name = "Playground",
		Color = Color3.fromRGB(85, 200, 255),
		FirstBarHeight = 10,
		Bars = {
			{ Gap = 4 },
			{ Gap = 7 },
			{ Gap = 7 },
			{ Gap = 8 },
			{ Gap = 8 },
			{ Gap = 9 },
		},
		EndGap = 6,
		EndDrop = 10,
	},
	{
		Name = "Jungle Gym",
		Color = Color3.fromRGB(120, 230, 110),
		FirstBarHeight = 10,
		Bars = {
			{ Gap = 4 },
			{ Gap = 9 },
			{ Gap = 10, Rise = 1.5 },
			{ Gap = 10, Rise = -2 },
			{ Gap = 11 },
			{ Gap = 11, Rise = 2, Width = 10 },
			{ Gap = 12, Width = 10 },
		},
		EndGap = 7,
		EndDrop = 10,
	},
	{
		Name = "Sky Rungs",
		Color = Color3.fromRGB(255, 170, 60),
		FirstBarHeight = 10,
		Bars = {
			{ Gap = 4 },
			{ Gap = 11, Width = 9 },
			{ Gap = 12, Rise = 2.5, Width = 9 },
			{ Gap = 13, Rise = -3, Width = 8 },
			{ Gap = 13, Rise = 2, Width = 8 },
			{ Gap = 14, Width = 8 },
			{ Gap = 14, Rise = -2, Width = 7 },
			{ Gap = 15, Rise = 1, Width = 7 },
		},
		EndGap = 8,
		EndDrop = 10,
	},
}

return StageDefinitions
