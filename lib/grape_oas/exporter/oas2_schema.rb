# frozen_string_literal: true

module GrapeOAS
  module Exporter
    class OAS2Schema
      include Concerns::TagBuilder
      include Concerns::SchemaIndexer

      def initialize(api_model:)
        @api = api_model
        @ref_tracker = Set.new
        @ref_schemas = {}
      end

      def generate
        {
          "swagger" => "2.0",
          "info" => build_info,
          "host" => build_host,
          "basePath" => build_base_path,
          "schemes" => build_schemes,
          "consumes" => build_consumes,
          "produces" => build_produces,
          "tags" => build_tags,
          "paths" => build_paths,
          "definitions" => build_definitions,
          "securityDefinitions" => build_security_definitions,
          "security" => build_security
        }.compact
      end

      private

      def build_info
        {
          "title" => @api.title,
          "version" => @api.version
        }
      end

      def build_host
        @api.host
      end

      def build_base_path
        @api.base_path
      end

      def build_schemes
        Array(@api.schemes).presence
      end

      def build_consumes
        media_types = @api.paths.flat_map do |path|
          path.operations.flat_map { |op| op.consumes || [] }
        end.uniq

        media_types.empty? ? [Constants::MimeTypes::JSON] : media_types
      end

      def build_produces
        media_types = @api.paths.flat_map do |path|
          path.operations.flat_map { |op| op.produces || [] }
        end.uniq

        media_types.empty? ? [Constants::MimeTypes::JSON] : media_types
      end

      def nullable_strategy
        @api.nullable_strategy || Constants::NullableStrategy::OAS2_DEFAULT
      end

      def build_paths
        OAS2::Paths.new(@api, @ref_tracker,
                        nullable_strategy: nullable_strategy,
                        composition_extensions: @api.oas2_composition_extensions,
                        suppress_default_error_response: @api.suppress_default_error_response,).build
      end

      def build_schema_or_ref(schema)
        if schema.respond_to?(:canonical_name) && schema.canonical_name
          ref_name = GrapeOAS.schema_ref_name.call(schema.canonical_name)
          @ref_tracker << schema.canonical_name
          { "$ref" => "#/definitions/#{ref_name}" }
        else
          build_schema(schema)
        end
      end

      def build_schema(schema)
        OAS2::Schema.new(schema, @ref_tracker, nullable_strategy: nullable_strategy,
                                               composition_extensions: @api.oas2_composition_extensions,).build
      end

      def build_definitions
        definitions = {}
        pending = @ref_tracker.to_a
        processed = Set.new

        # Add pre-registered models to pending
        Array(@api.registered_schemas).each do |schema|
          pending << schema.canonical_name if schema.respond_to?(:canonical_name) && schema.canonical_name
        end

        until pending.empty?
          canonical_name = pending.shift
          next if processed.include?(canonical_name)

          processed << canonical_name

          ref_name = GrapeOAS.schema_ref_name.call(canonical_name)
          schema = find_schema_by_canonical_name(canonical_name)
          definitions[ref_name] = build_schema(schema) if schema
          collect_refs(schema, pending) if schema

          @ref_tracker.to_a.each do |cn|
            pending << cn unless processed.include?(cn) || pending.include?(cn)
          end
        end

        definitions
      end

      # OAS2::Schema never emits additionalProperties, so following it would
      # add definitions that nothing references.
      def follow_additional_properties?
        false
      end

      def build_security_definitions
        return nil if @api.security_definitions.nil? || @api.security_definitions.empty?

        @api.security_definitions
      end

      def build_security
        return nil if @api.security.nil? || @api.security.empty?

        @api.security
      end
    end
  end
end
