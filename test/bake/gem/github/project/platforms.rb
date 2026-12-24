# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "bake/gem/github/project"
require "bake/gem/github/repository_context"

describe Bake::Gem::GitHub::Project do
	include Bake::Gem::GitHub::RepositoryContext
	
	before do
		path = File.join(repository, "config/release.yaml")
		platforms = {"java" => {"ruby" => "jruby-9.4", "build" => "rake compile", "files" => ["lib/example.jar"]}}
		File.write(path, YAML.dump(YAML.safe_load_file(path).merge("platforms" => platforms)))
	end
	
	# Build the ruby package, then a java package from the same specification, and verify them.
	def verify(source: File.read(File.join(repository, "lib/example/version.rb")))
		isolated_project(<<~RUBY)
			helper = Bake::Gem::Helper.new(Dir.pwd)
			helper.build_gem(signing_key: false)
			File.write("lib/example.jar", "Compiled classes")
			gemspec = helper.gemspec.dup
			gemspec.platform = "java"
			gemspec.files += ["lib/example.jar"]
			File.write("lib/example/version.rb", #{source.inspect})
			Bake::Gem::Helper.new(Dir.pwd, gemspec: gemspec).build_gem(signing_key: false)
			require "bake/context"
			registry = Bake::Registry::Aggregate.new
			registry.append_path(::Gem.loaded_specs.fetch("bake-gem-github").full_gem_path)
			Bake::Context.new(registry, Dir.pwd).call("gem:github:release:verify")
		RUBY
	end
	
	it "verifies the configured packages in pkg" do
		expect(verify).to be == ["example-1.0.0-java.gem"]
	end
	
	it "rejects a package built from different source" do
		expect{verify(source: "Changed")}.to raise_exception(RuntimeError, message: be =~ /different contents: lib\/example\/version.rb/)
	end
	
	it "rejects a missing package" do
		expect do
			isolated_project(<<~RUBY)
				Bake::Gem::Helper.new(Dir.pwd).build_gem(signing_key: false)
				Bake::Gem::GitHub::Project.new(Dir.pwd).verify_platforms
			RUBY
		end.to raise_exception(RuntimeError, message: be =~ /Missing package: example-1.0.0-java.gem/)
	end
end
