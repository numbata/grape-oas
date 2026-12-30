# frozen_string_literal: true

require "test_helper"

module GrapeOAS
  module Introspectors
    class EntityIntrospectorAdditionalPropertiesTest < Minitest::Test
      class StockEntity < Grape::Entity
        expose :sku, documentation: { type: String }
      end

      class WarehouseEntity < Grape::Entity
        expose :capacity, documentation: { type: Integer }
        expose :stock, using: StockEntity, documentation: { is_array: true }
      end

      class InventoryEntity < Grape::Entity
        expose :warehouses, documentation: { type: Hash, additional_properties: WarehouseEntity }
      end

      class TreeNodeEntity < Grape::Entity
        expose :label, documentation: { type: String }
        expose :children, documentation: { type: Hash, additional_properties: TreeNodeEntity }
      end

      class SelfMapEntity < Grape::Entity
        expose :label, documentation: { type: String }

        def self.documentation
          { additional_properties: self }
        end
      end

      class EntityLevelMapEntity < Grape::Entity
        expose :label, documentation: { type: String }

        def self.documentation
          { additional_properties: StockEntity }
        end
      end

      def test_entity_value_resolves_to_shared_canonical_schema
        registry = {}
        schema = EntityIntrospector.build_schema(InventoryEntity, registry: registry)
        value_schema = schema.properties["warehouses"].additional_properties

        assert_instance_of ApiModel::Schema, value_schema
        assert_same registry[WarehouseEntity], value_schema
        assert_equal %w[capacity stock], value_schema.properties.keys
        assert_same registry[StockEntity], value_schema.properties["stock"].items
      end

      def test_non_entity_values_pass_through_unchanged
        raw_hash = { "type" => "string" }
        [true, false, raw_hash].each do |value|
          entity = Class.new(Grape::Entity) do
            expose :meta, documentation: { type: Hash, additional_properties: value }
          end

          schema = EntityIntrospector.build_schema(entity)

          assert_same value, schema.properties["meta"].additional_properties
        end
      end

      def test_self_referencing_map_exposure_terminates
        registry = {}
        schema = EntityIntrospector.build_schema(TreeNodeEntity, registry: registry)

        assert_same schema, schema.properties["children"].additional_properties
        assert_same registry[TreeNodeEntity], schema
      end

      def test_entity_level_documentation_resolves_entity_value
        registry = {}
        schema = EntityIntrospector.build_schema(EntityLevelMapEntity, registry: registry)

        assert_same registry[StockEntity], schema.additional_properties
      end

      def test_entity_level_self_reference_terminates
        schema = EntityIntrospector.build_schema(SelfMapEntity)

        assert_same schema, schema.additional_properties
      end
    end
  end
end
