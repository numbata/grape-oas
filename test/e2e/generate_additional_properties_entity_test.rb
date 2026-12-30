# frozen_string_literal: true

require "test_helper"

module GrapeOAS
  class GenerateAdditionalPropertiesEntityTest < Minitest::Test
    class StockEntity < Grape::Entity
      expose :sku, documentation: { type: String }
      expose :quantity, documentation: { type: Integer }
    end

    class WarehouseEntity < Grape::Entity
      expose :capacity, documentation: { type: Integer }
      expose :stock, using: StockEntity, documentation: { is_array: true }
    end

    class InventoryEntity < Grape::Entity
      expose :warehouses, documentation: { type: Hash, additional_properties: WarehouseEntity }
      expose :complete, documentation: { type: "Boolean" }
    end

    class InventoryAPI < Grape::API
      format :json
      desc "Inventory per warehouse", success: InventoryEntity
      get "/inventory" do
        present({ warehouses: {}, complete: true }, with: InventoryEntity)
      end
    end

    def schema_name(schemas, suffix)
      schemas.keys.grep(/#{suffix}\z/).first
    end

    def test_oas3_map_values_reference_registered_component
      %i[oas3 oas31].each do |dialect|
        spec = GrapeOAS.generate(app: InventoryAPI, schema_type: dialect)

        assert OASValidator.validate!(spec)
        schemas = spec.dig("components", "schemas")
        warehouse = schema_name(schemas, "WarehouseEntity")
        inventory = schemas.fetch(schema_name(schemas, "InventoryEntity"))

        assert_equal(
          { "type" => "object", "additionalProperties" => { "$ref" => "#/components/schemas/#{warehouse}" } },
          inventory.dig("properties", "warehouses"),
          "#{dialect}: map exposure must reference the value entity",
        )
        assert schemas.key?(warehouse), "#{dialect}: value entity must be registered"
        assert schema_name(schemas, "StockEntity"), "#{dialect}: value entity's own refs must be registered"
      end
    end

    def test_oas3_response_validates_against_generated_map_schema
      payload = {
        "warehouses" => { "north" => { "capacity" => 10, "stock" => [{ "sku" => "A1", "quantity" => 2 }] } },
        "complete" => true
      }

      %i[oas3 oas31].each do |dialect|
        spec = GrapeOAS.generate(app: InventoryAPI, schema_type: dialect)
        schemas = spec.dig("components", "schemas")
        validator = JSONSchemer.openapi(spec).schema(schema_name(schemas, "InventoryEntity"))

        assert validator.valid?(payload), "#{dialect}: valid map payload rejected"
        refute validator.valid?(payload.merge("warehouses" => { "north" => "not an object" })),
               "#{dialect}: map values must be checked against the value entity"
      end
    end

    def test_oas2_omits_additional_properties_and_value_definitions
      spec = GrapeOAS.generate(app: InventoryAPI, schema_type: :oas2)

      assert OASValidator.validate!(spec)
      definitions = spec.fetch("definitions")
      inventory = definitions.fetch(schema_name(definitions, "InventoryEntity"))

      assert_equal({ "type" => "object" }, inventory.dig("properties", "warehouses"))
      assert_nil schema_name(definitions, "WarehouseEntity")
      assert_nil schema_name(definitions, "StockEntity")
    end
  end
end
