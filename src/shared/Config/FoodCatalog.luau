--!strict

export type FoodItemId = "MineralWater" | "IsotonicDrink" | "AthleteMealBox" | "HighProteinPlate"

export type FoodItemDefinition = {
	id: FoodItemId,
	displayName: string,
	description: string,
	price: number,
	energy: number,
	hunger: number,
	fatigue: number,
	sortOrder: number,
}

local Items: { [string]: FoodItemDefinition } = table.freeze({
	MineralWater = table.freeze({
		id = "MineralWater" :: FoodItemId,
		displayName = "Mineral Water",
		description = "Hidrasi dasar cepat untuk menjaga kesegaran latihan.",
		price = 15,
		energy = 10,
		hunger = 5,
		fatigue = 0,
		sortOrder = 1,
	}),
	IsotonicDrink = table.freeze({
		id = "IsotonicDrink" :: FoodItemId,
		displayName = "Isotonic Drink",
		description = "Minuman elektrolit untuk memulihkan energi dan mengurangi lelah ringan.",
		price = 35,
		energy = 25,
		hunger = 10,
		fatigue = -5,
		sortOrder = 2,
	}),
	AthleteMealBox = table.freeze({
		id = "AthleteMealBox" :: FoodItemId,
		displayName = "Athlete Meal Box",
		description = "Porsi makan seimbang standar kantin ATDC.",
		price = 45,
		energy = 15,
		hunger = 45,
		fatigue = 0,
		sortOrder = 3,
	}),
	HighProteinPlate = table.freeze({
		id = "HighProteinPlate" :: FoodItemId,
		displayName = "High Protein Plate",
		description = "Menu nutrisi tinggi protein untuk pemulihan energi dan rasa kenyang optimal.",
		price = 75,
		energy = 30,
		hunger = 65,
		fatigue = -5,
		sortOrder = 4,
	}),
})

local OrderedIds: { FoodItemId } = table.freeze({
	"MineralWater",
	"IsotonicDrink",
	"AthleteMealBox",
	"HighProteinPlate",
})

local function getItem(itemId: string): FoodItemDefinition?
	return Items[itemId]
end

local FoodCatalog = table.freeze({
	Items = Items,
	OrderedIds = OrderedIds,
	GetItem = getItem,
})

return FoodCatalog
