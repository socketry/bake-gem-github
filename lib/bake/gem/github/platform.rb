# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "rubygems/package"
require "zlib"

module Bake
	module Gem
		module GitHub
			# An additional platform package, built by another Ruby and checked against the ruby platform package before it is trusted.
			class Platform
				# The entries of an unsigned package.
				ENTRIES = ["checksums.yaml.gz", "data.tar.gz", "metadata.gz"].freeze
				
				# Specification attributes which depend on the platform or the build environment. Platform, files, and extensions are checked separately.
				VARIABLE_ATTRIBUTES = [:date, :extensions, :files, :platform, :require_paths, :rubygems_version].freeze
				
				# Load the additional platforms from the release configuration.
				# @parameter config [Hash] Release configuration with string keys.
				# @returns [Array(Platform)] The configured platforms, or an empty array when only the ruby platform is published.
				# @raises [ArgumentError] If a platform is invalid.
				def self.load(config)
					platforms = config.fetch("platforms", {})
					raise ArgumentError, "Expected platforms to map each platform name to its build." unless platforms.is_a?(Hash)
					
					return platforms.map{|name, options| new(name, options)}
				end
				
				# @parameter name [String] The RubyGems platform name, e.g. `java`.
				# @parameter options [Hash] The `ruby` version and `build` command which produce the package, and the `files` it adds to the ruby package.
				# @raises [ArgumentError] If the platform is invalid.
				def initialize(name, options)
					unless name.is_a?(String) && name.match?(/\A[a-z0-9][\w-]*\z/) && name != "ruby"
						raise ArgumentError, "Invalid platform name: #{name.inspect}."
					end
					unless options.is_a?(Hash) && options.keys.sort == ["build", "files", "ruby"]
						raise ArgumentError, "Platform #{name} requires ruby, build and files."
					end
					
					@name = name
					@ruby, @build, @files = options.values_at("ruby", "build", "files")
					
					unless [@ruby, @build].all?{|value| value.is_a?(String) && !value.strip.empty?}
						raise ArgumentError, "Platform #{name} requires a ruby version and build command."
					end
					unless @files.is_a?(Array) && @files.any? && @files.all?{|path| path.is_a?(String) && path.match?(/\A[^\/]/)}
						raise ArgumentError, "Platform #{name} requires the relative paths of the files it adds."
					end
				end
				
				# @attribute [String] The RubyGems platform name.
				attr :name
				
				# @attribute [String] The Ruby version which builds the package, in the format accepted by `ruby/setup-ruby`.
				attr :ruby
				
				# @attribute [String] The command which generates the additional files.
				attr :build
				
				# @attribute [Array(String)] The files added to the contents of the ruby package.
				attr :files
				
				# @returns [String] The name of the workflow job and artifact providing the package.
				def job
					"package-#{@name}"
				end
				
				# @parameter name [String] The gem name.
				# @parameter version [String] The gem version.
				# @returns [String] The filename of the package, as used by RubyGems.
				def file_name(name, version)
					"#{name}-#{version}-#{@name}.gem"
				end
				
				# Check that a package differs from the ruby package only by its platform, the declared files, and any extensions it omits.
				# @parameter path [String] The untrusted platform package.
				# @parameter reference [String] The ruby package built from the validated source.
				# @raises [RuntimeError] If the package has unexpected metadata or contents.
				# @raises [Gem::Package::Error] If the package is malformed.
				def verify(path, reference)
					raise "Missing package: #{File.basename(path)}." unless File.file?(path)
					
					expected = load_specification(reference)
					actual = load_specification(path)
					
					unless File.basename(path) == file_name(expected.name, expected.version) && actual.original_platform.to_s == @name && actual.platform == ::Gem::Platform.new(@name)
						raise "Package is not for the #{@name} platform: #{File.basename(path)}."
					end
					
					verify_specification(actual, expected)
					verify_contents(actual, read_contents(path), read_contents(reference))
				end
				
				private
				
				def load_specification(path)
					names = File.open(path, "rb"){|file| ::Gem::Package::TarReader.new(file).map(&:full_name)}
					raise "Unexpected package entries: #{names.sort.join(', ')}." unless names.sort == ENTRIES
					
					package = ::Gem::Package.new(path)
					package.verify
					
					return package.spec
				end
				
				# Dependencies, executables, and other metadata can execute code on installation, so must match the validated source.
				def verify_specification(actual, expected)
					# RubyGems adds the extension directory to `require_paths`, so compare the original value:
					attributes = ::Gem::Specification.attribute_names - VARIABLE_ATTRIBUTES + [:raw_require_paths]
					different = attributes.reject{|name| actual.public_send(name) == expected.public_send(name)}
					raise "The #{@name} package has different metadata: #{different.join(', ')}." if different.any?
					
					extensions = actual.extensions - expected.extensions
					raise "The #{@name} package has unexpected extensions: #{extensions.join(', ')}." if extensions.any?
				end
				
				def verify_contents(specification, actual, expected)
					raise "The ruby package already contains files declared by the #{@name} platform." if @files.any?{|path| expected.key?(path)}
					
					names = (expected.keys + @files).sort
					different = (actual.keys - names) | (names - actual.keys)
					different |= expected.keys.reject{|name| actual[name] == expected[name]}
					different |= @files.reject{|name| actual[name]&.first == "0"}
					raise "The #{@name} package has different contents: #{different.sort.join(', ')}." if different.any?
					raise "The #{@name} package lists different files." unless specification.files.sort == names
				end
				
				# Read the type, mode, link target, and bytes of every packaged file, without extracting them.
				def read_contents(path)
					contents = {}
					
					File.open(path, "rb") do |file|
						::Gem::Package::TarReader.new(file).seek("data.tar.gz") do |data|
							Zlib::GzipReader.wrap(data) do |input|
								::Gem::Package::TarReader.new(input).each do |entry|
									name = entry.full_name
									raise "Duplicate package file: #{name}." if contents.key?(name)
									
									contents[name] = [entry.header.typeflag, entry.header.mode, entry.header.linkname, entry.read]
								end
								
								# RubyGems stops here, but other tools could extract anything which follows:
								if input.read.match?(/[^\0]/n) || input.unused || !data.eof?
									raise "Unexpected data after the package files."
								end
							end
						end
					end
					
					return contents
				end
			end
		end
	end
end
