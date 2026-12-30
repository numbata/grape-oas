# frozen_string_literal: true

module GrapeOAS
  module Exporter
    module Concerns
      # Shared schema indexing and reference collection logic for OAS2 and OAS3 schema exporters.
      # Handles building schema indexes from operations and collecting nested schema references.
      module SchemaIndexer
        def find_schema_by_canonical_name(canonical_name)
          schema = @ref_schemas[canonical_name] || schema_index[canonical_name]
          ensure_unique_schema_ref_name!(canonical_name) if schema
          schema
        end

        def schema_index
          @schema_index ||= build_schema_index
        end

        def ensure_unique_schema_ref_name!(canonical_name)
          ref_name = GrapeOAS.schema_ref_name.call(canonical_name)
          canonical_names_by_ref = @canonical_names_by_ref ||= {}
          existing_name = canonical_names_by_ref[ref_name]

          if existing_name && existing_name != canonical_name
            raise ArgumentError,
                  "Schema reference name #{ref_name.inspect} is generated for both " \
                  "#{existing_name.inspect} and #{canonical_name.inspect}; " \
                  "configure GrapeOAS.schema_ref_name to generate unique names"
          end

          canonical_names_by_ref[ref_name] = canonical_name
        end

        def build_schema_index
          index = {}
          # Index schemas from operations
          @api.paths.each do |path|
            path.operations.each do |op|
              collect_schemas_from_operation(op, index)
            end
          end
          # Index pre-registered models
          Array(@api.registered_schemas).each do |schema|
            index_schema(schema, index)
          end
          index
        end

        def collect_schemas_from_operation(operation, index)
          Array(operation.parameters).each do |param|
            index_schema(param.schema, index)
          end

          if operation.request_body
            Array(operation.request_body.media_types).each do |media_type|
              index_schema(media_type.schema, index)
            end
          end

          Array(operation.responses).each do |resp|
            Array(resp.media_types).each do |media_type|
              index_schema(media_type.schema, index)
            end
          end
        end

        def index_schema(schema, index, seen = Set.new)
          return unless schema

          schema_id = schema.object_id
          return if seen.include?(schema_id)

          seen << schema_id
          index[schema.canonical_name] ||= schema if schema.respond_to?(:canonical_name) && schema.canonical_name
          index_schema(schema.items, index, seen) if schema.respond_to?(:items) && schema.items
          schema.properties.each_value { |child| index_schema(child, index, seen) } if schema.respond_to?(:properties) && schema.properties
          index_schema(additional_properties_schema(schema), index, seen)
          %i[all_of one_of any_of].each do |composition|
            next unless schema.respond_to?(composition)

            Array(schema.public_send(composition)).each { |child| index_schema(child, index, seen) }
          end
        end

        def collect_refs(schema, pending, seen = Set.new)
          return unless schema

          if schema.respond_to?(:canonical_name) && schema.canonical_name
            return if seen.include?(schema.canonical_name)

            seen << schema.canonical_name
            @ref_schemas[schema.canonical_name] ||= schema
          end

          if schema.respond_to?(:properties) && schema.properties
            schema.properties.each_value do |prop|
              if prop.respond_to?(:canonical_name) && prop.canonical_name
                pending << prop.canonical_name
                @ref_schemas[prop.canonical_name] ||= prop
              end
              collect_refs(prop, pending, seen)
            end
          end
          collect_refs(schema.items, pending, seen) if schema.respond_to?(:items) && schema.items
          collect_refs(additional_properties_schema(schema), pending, seen) if follow_additional_properties?

          # Handle allOf/oneOf/anyOf composition (for inheritance/polymorphism)
          %i[all_of one_of any_of].each do |composition_type|
            next unless schema.respond_to?(composition_type) && schema.send(composition_type)

            schema.send(composition_type).each do |sub_schema|
              if sub_schema.respond_to?(:canonical_name) && sub_schema.canonical_name
                pending << sub_schema.canonical_name
                @ref_schemas[sub_schema.canonical_name] ||= sub_schema
              end
              collect_refs(sub_schema, pending, seen)
            end
          end
        end

        def follow_additional_properties?
          true
        end

        def additional_properties_schema(schema)
          value = schema.additional_properties if schema.respond_to?(:additional_properties)
          value if value.is_a?(ApiModel::Schema)
        end
      end
    end
  end
end
