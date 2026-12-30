# frozen_string_literal: true

module GrapeOAS
  module Introspectors
    # Introspector for Grape::Entity classes.
    # Extracts schema information from entity exposures and documentation.
    class EntityIntrospector
      extend Base
      include GrapeOAS::ApiModelBuilders::Concerns::TypeResolver
      include GrapeOAS::ApiModelBuilders::Concerns::OasUtilities

      # Checks if the subject is a Grape::Entity class.
      #
      # @param subject [Object] The object to check
      # @return [Boolean] true if subject is a Grape::Entity class
      def self.handles?(subject)
        return false unless defined?(Grape::Entity)
        return subject <= Grape::Entity if subject.is_a?(Class)
        return false unless subject.is_a?(String) || subject.is_a?(Symbol)

        const_name = subject.to_s
        return false unless const_name.match?(/\A[A-Z]/)
        return false unless Object.const_defined?(const_name, false)

        klass = Object.const_get(const_name, false)
        klass.is_a?(Class) && klass <= Grape::Entity
      rescue NameError
        false
      end

      # Builds a schema from a Grape::Entity class.
      #
      # @param subject [Class, String, Symbol] Entity class or its name
      # @param stack [Array] Recursion stack for cycle detection
      # @param registry [Hash] Schema registry for caching
      # @return [ApiModel::Schema] The built schema
      def self.build_schema(subject, stack: [], registry: {})
        entity_class = resolve_entity_class(subject)
        return nil unless entity_class

        new(entity_class, stack: stack, registry: registry).build_schema
      end

      # Resolves a subject to an entity class.
      #
      # @param subject [Class, String, Symbol] Entity class or its name
      # @return [Class, nil] The resolved entity class
      def self.resolve_entity_class(subject)
        return subject if subject.is_a?(Class) && defined?(Grape::Entity) && subject <= Grape::Entity
        return nil unless subject.is_a?(String) || subject.is_a?(Symbol)

        const_name = subject.to_s
        return nil unless Object.const_defined?(const_name, false)

        klass = Object.const_get(const_name, false)
        klass if klass.is_a?(Class) && defined?(Grape::Entity) && klass <= Grape::Entity
      rescue NameError
        nil
      end

      def initialize(entity_class, stack: [], registry: {})
        @entity_class = entity_class
        @stack = stack
        @registry = registry
      end

      def build_schema
        return cached_schema if cached_schema_available?
        return build_inherited_schema if inherits_with_discriminator?

        schema = initialize_or_reuse_schema
        return cycle_tracker.handle_cycle(schema) if cycle_tracker.cyclic_reference?

        cycle_tracker.with_tracking { populate_schema(schema) }
      end

      private

      def cached_schema_available?
        built = @registry[@entity_class]
        built && !built.properties.empty?
      end

      def cached_schema
        @registry[@entity_class]
      end

      def initialize_or_reuse_schema
        @registry[@entity_class] ||= ApiModel::Schema.new(
          type: Constants::SchemaTypes::OBJECT,
          canonical_name: resolve_canonical_name,
          description: nil,
          nullable: nil,
        )
      end

      def resolve_canonical_name
        EntityIntrospectorSupport.resolve_canonical_name(@entity_class)
      end

      def populate_schema(schema)
        doc = entity_doc
        apply_schema_metadata(schema, doc)
        exposure_processor.add_exposures_to_schema(schema)
        schema
      end

      def apply_schema_metadata(schema, doc)
        schema.description ||= EntityIntrospectorSupport::PropertyExtractor.extract_description(doc)
        schema.nullable = EntityIntrospectorSupport::PropertyExtractor.extract_nullable(doc) if schema.nullable.nil?
        EntityIntrospectorSupport::PropertyExtractor.apply_entity_level_properties(schema, doc)
        resolve_additional_properties(schema)
        apply_extensions(schema, doc)
        discriminator_handler.apply(schema)
      end

      def resolve_additional_properties(schema)
        return if schema.additional_properties.nil?

        resolver = EntityIntrospectorSupport::TypeSchemaResolver.new(stack: @stack, registry: @registry)
        schema.additional_properties = resolver.resolve_additional_properties(schema.additional_properties)
      end

      def apply_extensions(schema, doc)
        root_ext = extract_extensions(doc)
        schema.extensions = root_ext if root_ext
      end

      # Grape::Entity.documentation is a per-exposure aggregate, not root-level
      # documentation; only an entity's own override counts as the latter.
      def entity_doc
        return {} unless @entity_class.respond_to?(:documentation)
        return {} if @entity_class.method(:documentation).owner == Grape::Entity.singleton_class

        DocKeyNormalizer.normalize(@entity_class.documentation || {})
      rescue NoMethodError
        {}
      end

      def inherits_with_discriminator?
        EntityIntrospectorSupport::InheritanceBuilder.inherits_with_discriminator?(@entity_class)
      end

      def build_inherited_schema
        parent = EntityIntrospectorSupport::InheritanceBuilder.find_parent_entity(@entity_class)
        inheritance_builder.build_inherited_schema(parent)
      end

      def cycle_tracker
        @cycle_tracker ||= EntityIntrospectorSupport::CycleTracker.new(@entity_class, @stack)
      end

      def discriminator_handler
        @discriminator_handler ||= EntityIntrospectorSupport::DiscriminatorHandler.new(@entity_class)
      end

      def exposure_processor
        @exposure_processor ||= EntityIntrospectorSupport::ExposureProcessor.new(
          @entity_class,
          stack: @stack,
          registry: @registry,
        )
      end

      def inheritance_builder
        @inheritance_builder ||= EntityIntrospectorSupport::InheritanceBuilder.new(
          @entity_class,
          stack: @stack,
          registry: @registry,
        )
      end
    end
  end
end
