# frozen_string_literal: true

# Traits are real AFCD Release 3 rows (subset of columns). Values are per 100 g.
FactoryBot.define do
  factory :food do
    sequence(:public_food_key) { |n| format("TEST%04d", n) }
    sequence(:food_name) { |n| "Test food #{n}" }
    classification { "99999" }
    derivation { "Analysed" }

    trait :apple_fuji do
      public_food_key { "F000091" }
      classification { "16101" }
      food_name { "Apple, fuji, unpeeled, raw" }
      energy_with_dietary_fibre_equated { 245 }
      energy_without_dietary_fibre_equated { 226 }
      protein { 0.3 }
      fat_total { 0.3 }
      available_carbohydrate_without_sugar_alcohols { 12.1 }
      total_dietary_fibre { 2.4 }
      total_sugars { 12.1 }
      sodium_na { 2 }
      vitamin_c { 5 }
    end

    trait :apple_golden_delicious do
      public_food_key { "F000092" }
      classification { "16101" }
      food_name { "Apple, golden delicious, unpeeled, raw" }
      energy_with_dietary_fibre_equated { 217 }
      protein { 0.3 }
      fat_total { 0.0 }
      available_carbohydrate_without_sugar_alcohols { 11.6 }
      total_dietary_fibre { 2.4 }
      total_sugars { 11.6 }
      sodium_na { 1 }
      vitamin_c { 5 }
    end

    trait :cider_apple do
      public_food_key { "F002955" }
      classification { "29401" }
      food_name { "Cider, apple (alcohol ~4-5% v/v)" }
      energy_with_dietary_fibre_equated { 209 }
      protein { 0.0 }
      fat_total { 0.0 }
      available_carbohydrate_without_sugar_alcohols { 5.6 }
      total_dietary_fibre { 0.0 }
      total_sugars { 5.6 }
      sodium_na { 3 }
    end

    trait :juice_apple do
      public_food_key { "F004663" }
      classification { "11301" }
      food_name { "Juice, apple, commercial, added vitamin C" }
      energy_with_dietary_fibre_equated { 121 }
      protein { 0.2 }
      fat_total { 0.0 }
      available_carbohydrate_without_sugar_alcohols { 7.0 }
      total_dietary_fibre { 0.2 }
      total_sugars { 7.0 }
      sodium_na { 6 }
      vitamin_c { 31 }
    end

    trait :beef_mince do
      public_food_key { "F000666" }
      classification { "18101" }
      food_name { "Beef, mince, lower fat, raw" }
      energy_with_dietary_fibre_equated { 541 }
      protein { 22.9 }
      fat_total { 4.1 }
      available_carbohydrate_without_sugar_alcohols { 0.0 }
      total_dietary_fibre { 0.0 }
      total_sugars { 0.0 }
      sodium_na { 68 }
    end
  end
end
