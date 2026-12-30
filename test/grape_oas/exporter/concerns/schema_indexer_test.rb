# frozen_string_literal: true

require "test_helper"

module GrapeOAS
  module Exporter
    module Concerns
      class SchemaIndexerTest < Minitest::Test
        class Host
          include SchemaIndexer

          def initialize
            @ref_schemas = {}
          end
        end

        def setup
          @host = Host.new
        end

        def test_index_schema_indexes_direct_canonical_named_schema
          schema = ApiModel::Schema.new(type: "object", canonical_name: "Direct::Entity")
          index = {}

          @host.index_schema(schema, index)

          assert_same schema, index["Direct::Entity"]
        end

        def test_index_schema_recurses_into_items_for_array_wrapper_without_canonical_name
          nested = ApiModel::Schema.new(type: "object", canonical_name: "Nested::Entity")
          array_wrapper = ApiModel::Schema.new(type: "array", items: nested)
          index = {}

          @host.index_schema(array_wrapper, index)

          assert_same nested, index["Nested::Entity"],
                      "entity reachable only via array wrapper must be indexed"
        end

        def test_index_schema_indexes_named_schema_and_items
          nested = ApiModel::Schema.new(type: "object", canonical_name: "Nested::Entity")
          paginated = ApiModel::Schema.new(type: "array", canonical_name: "PaginatedResponse", items: nested)
          index = {}

          @host.index_schema(paginated, index)

          assert_same paginated, index["PaginatedResponse"]
          assert_same nested, index["Nested::Entity"]
        end

        def test_index_schema_recurses_through_nested_array_of_array
          deep = ApiModel::Schema.new(type: "object", canonical_name: "Deep::Entity")
          inner_array = ApiModel::Schema.new(type: "array", items: deep)
          outer_array = ApiModel::Schema.new(type: "array", items: inner_array)
          index = {}

          @host.index_schema(outer_array, index)

          assert_same deep, index["Deep::Entity"]
        end

        def test_index_schema_preserves_existing_entry_on_collision
          first = ApiModel::Schema.new(type: "object", canonical_name: "Collision::Entity")
          second = ApiModel::Schema.new(type: "object", canonical_name: "Collision::Entity")
          index = { "Collision::Entity" => first }

          @host.index_schema(second, index)

          assert_same first, index["Collision::Entity"]
        end

        def test_index_schema_stops_items_recursion_on_cycles
          schema = ApiModel::Schema.new(type: "array", canonical_name: "Recursive::Entity")
          schema.items = schema
          index = {}

          @host.index_schema(schema, index)

          assert_same schema, index["Recursive::Entity"]
        end

        def test_index_schema_follows_nested_compositions_and_properties_without_looping
          child = ApiModel::Schema.new(canonical_name: "Nested", type: "object")
          %i[all_of one_of any_of].each do |composition|
            wrapper = ApiModel::Schema.new(**{ composition => [child] })
            root = ApiModel::Schema.new(type: "object", properties: { "nested" => wrapper })
            child.properties["back"] = root
            index = {}

            @host.index_schema(root, index)

            assert_same child, index["Nested"]
          end
        end

        def test_index_schema_follows_additional_properties_schema
          value = ApiModel::Schema.new(type: "object", canonical_name: "Map::Value")
          map = ApiModel::Schema.new(type: "object", additional_properties: value)
          index = {}

          @host.index_schema(map, index)

          assert_same value, index["Map::Value"]
        end

        def test_collect_refs_registers_additional_properties_schema_and_its_refs
          nested = ApiModel::Schema.new(type: "object", canonical_name: "Map::Nested")
          value = ApiModel::Schema.new(type: "object", canonical_name: "Map::Value")
          value.add_property("nested", nested)
          root = ApiModel::Schema.new(type: "object", canonical_name: "Map::Root")
          root.add_property("map", ApiModel::Schema.new(type: "object", additional_properties: value))
          pending = []

          @host.collect_refs(root, pending)

          assert_equal %w[Map::Nested], pending
          assert_same value, @host.instance_variable_get(:@ref_schemas)["Map::Value"]
          assert_same nested, @host.instance_variable_get(:@ref_schemas)["Map::Nested"]
        end

        def test_collect_refs_ignores_boolean_additional_properties
          root = ApiModel::Schema.new(type: "object", additional_properties: false)
          pending = []

          @host.collect_refs(root, pending)

          assert_empty pending
        end

        def test_collect_refs_skips_additional_properties_when_host_opts_out
          host = Class.new(Host) do
            def follow_additional_properties?
              false
            end
          end.new
          value = ApiModel::Schema.new(type: "object", canonical_name: "Map::Value")
          value.add_property("nested", ApiModel::Schema.new(type: "object", canonical_name: "Map::Nested"))
          pending = []

          host.collect_refs(ApiModel::Schema.new(type: "object", additional_properties: value), pending)

          assert_empty pending
          assert_empty host.instance_variable_get(:@ref_schemas)
        end

        def test_index_schema_noop_on_nil
          index = {}

          @host.index_schema(nil, index)

          assert_empty index
        end

        def test_index_schema_noop_on_schema_without_canonical_name_and_no_items
          schema = ApiModel::Schema.new(type: "string")
          index = {}

          @host.index_schema(schema, index)

          assert_empty index
        end
      end
    end
  end
end
