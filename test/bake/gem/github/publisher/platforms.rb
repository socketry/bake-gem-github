# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "bake/gem/github/package_context"
require "bake/gem/github/recovery_publisher"

describe "Publishing several platforms" do
	include Bake::Gem::GitHub::PackageContext
	
	let(:repository) {File.join(root, "repository")}
	let(:files) {["example-1.0.1-java.gem", "example-1.0.1.gem"]}
	let(:artifact) {"release-#{'a' * 40}"}
	let(:publisher) {Bake::Gem::GitHub::RecoveryPublisher.new(repository)}
	let(:pkg) {File.join(repository, "pkg")}
	
	before do
		Bake::Gem::GitHub::Setup.new(repository).generate(repository: "socketry/example", checks: ["Test"])
		path = File.join(repository, "config/release.yaml")
		File.write(path, YAML.dump(YAML.safe_load_file(path).merge("platforms" => {"java" => platform_options})))
		
		@builds = 0
		mock(publisher) do |wrapper|
			wrapper.replace(:build_package) do |path|
				@builds += 1
				FileUtils.cp(ruby_package, path)
				File.join(path, "example-1.0.1.gem")
			end
		end
		provide({files.first => File.binread(java_package)})
	end
	
	# Replace the artifact uploaded by the platform build job.
	def provide(contents, name: "package-java")
		publisher.platform_artifacts[name] = contents
		publisher.artifacts = [{"name" => name, "expired" => false}]
	end
	
	def build
		expect(ENV).to receive(:fetch).with("GITHUB_RUN_ID").and_return("123")
		publisher.build(42)
	end
	
	# Sign and retain the packages, as the workflow does between building and publishing.
	def sign
		files.each{|file| File.write(File.join(pkg, "#{file}.sigstore.json"), JSON.generate(mediaType: "test"))}
		File.write(File.join(pkg, "provenance.sigstore.json"), "{}")
	end
	
	def originals
		files.to_h{|file| [file, File.binread(File.join(pkg, file))]}
	end
	
	# Start again on a new runner, where a second platform build produced different bytes.
	def rerun
		FileUtils.rm_rf(pkg)
		provide({files.first => "Rebuilt"})
		
		return build
	end
	
	it "records every package with the ruby package last" do
		receipt = build
		
		expect(receipt).not.to have_keys(:file, :sha256)
		expect(receipt.fetch(:packages)).to be == [
			{platform: "java", file: files.first, sha256: Digest::SHA256.file(java_package).hexdigest},
			{platform: "ruby", file: files.last, sha256: Digest::SHA256.file(ruby_package).hexdigest},
		]
		expect(publisher.load_receipt).to be == receipt
	end
	
	it "emits every package for signing" do
		output = File.join(root, "output")
		original, ENV["GITHUB_OUTPUT"] = ENV["GITHUB_OUTPUT"], output
		begin
			build
		ensure
			ENV["GITHUB_OUTPUT"] = original
		end
		
		expect(File.readlines(output, chomp: true)).to be == ["packages<<PACKAGES", *files.map{|file| "pkg/#{file}"}, "PACKAGES", "artifact=#{artifact}", "restored=false"]
	end
	
	it "publishes, attests and preserves every package" do
		receipt = build
		sign
		publisher.publish(42)
		
		expect(publisher.uploads).to be == files
		expect(publisher.remote_digests).to be == receipt.fetch(:packages).to_h{|package| package.values_at(:platform, :sha256)}
		expect(publisher.stored_files.keys).to be == ["release.tar", *files.flat_map{|file| [file, "#{file}.sigstore.json"]}, "release.json", "provenance.sigstore.json"]
		
		signed = publisher.commands.select{|arguments| arguments[0, 4] == ["gem", "exec", "sigstore-cli:0.2.3", "verify"]}.map{|arguments| File.basename(arguments[4])}
		attested = publisher.commands.select{|arguments| arguments[0, 3] == ["gh", "attestation", "verify"]}.map{|arguments| File.basename(arguments[3])}
		expect(signed).to be == files
		expect(attested).to be == [*files, "release.json"]
		
		release = publisher.releases.first
		expect(release.fetch("draft")).to be == false
		receipt.fetch(:packages).each do |package|
			expect(release.fetch("body")).to be(:include?, "SHA256 (#{package.fetch(:file)}): #{package.fetch(:sha256)}\n")
		end
	end
	
	it "verifies and preserves every package before the first upload" do
		build
		sign
		publisher.publish(42)
		
		upload = publisher.commands.index{|arguments| arguments[0, 2] == ["gem", "push"]}
		checks = publisher.commands.each_index.select{|index| publisher.commands[index].include?("verify") || publisher.commands[index][0, 3] == ["gh", "release", "upload"]}
		expect(checks.size).to be == 5 + 7
		expect(checks.max).to be < upload
	end
	
	with "a failed upload" do
		def tagged?
			publisher.commands.any?{|arguments| arguments[0, 2] == ["git", "tag"] && arguments[2] != "--list"}
		end
		
		{first: [], second: ["example-1.0.1-java.gem"]}.each_with_index do |(position, uploaded), index|
			it "uploads only the remaining original packages after the upload fails", unique: position.to_s do
				receipt = build
				sign
				bytes = originals
				publisher.fail_push = files[index]
				
				expect{publisher.publish(42)}.to raise_exception(RuntimeError, message: be =~ /Upload failed/)
				expect(publisher.remote_digests.keys).to be == uploaded.map{"java"}
				expect(publisher.releases.first.fetch("draft")).to be == true
				expect(tagged?).to be == false
				
				publisher.fail_push = nil
				publisher.commands.clear
				
				expect(rerun).to be == receipt
				expect(originals).to be == bytes
				publisher.publish(42)
				
				expect(@builds).to be == 1
				expect(publisher.uploads).to be == files - uploaded
				expect(publisher.remote_digests).to be == receipt.fetch(:packages).to_h{|package| package.values_at(:platform, :sha256)}
				expect(publisher.releases.first.fetch("draft")).to be == false
				expect(tagged?).to be == true
			end
		end
		
		it "does not tag or publish the release until the registry serves every package" do
			build
			sign
			publisher.fail_registry = true
			
			expect{publisher.publish(42)}.to raise_exception(RuntimeError, message: be =~ /Registry verification failed/)
			expect(publisher.remote_digests.size).to be == 2
			expect(publisher.releases.first.fetch("draft")).to be == true
			expect(tagged?).to be == false
			
			publisher.fail_registry = false
			publisher.commands.clear
			rerun
			publisher.publish(42)
			
			expect(publisher.uploads).to be == []
			expect(tagged?).to be == true
		end
		
		it "restores the originals even if no platform build is available" do
			receipt = build
			sign
			publisher.fail_push = files.last
			expect{publisher.publish(42)}.to raise_exception(RuntimeError)
			publisher.fail_push = nil
			FileUtils.rm_rf(pkg)
			publisher.artifacts = []
			
			expect(build).to be == receipt
		end
		
		it "restores the originals from the retained workflow artifact" do
			receipt = build
			sign
			publisher.stored_files.merge!(Dir.children(pkg).to_h{|file| [file, File.binread(File.join(pkg, file))]})
			FileUtils.rm_rf(pkg)
			publisher.artifacts = [{"name" => artifact, "expired" => false}]
			
			expect(build).to be == receipt
			expect(@builds).to be == 1
		end
	end
	
	it "refuses to rebuild if any platform is already published" do
		["java", "ruby"].each do |platform|
			publisher.remote_digests.clear
			publisher.remote_digests[platform] = "published"
			
			expect{build}.to raise_exception(RuntimeError, message: be =~ /already published/)
		end
		expect(@builds).to be == 0
	end
	
	it "uploads nothing if any published package has different bytes" do
		["java", "ruby"].each do |platform|
			build
			sign
			publisher.remote_digests[platform] = "different"
			
			expect{publisher.publish(42)}.to raise_exception(RuntimeError, message: be =~ /different bytes/)
			expect(publisher.uploads).to be == []
			expect(publisher.releases).to be == []
			publisher.remote_digests.clear
		end
	end
	
	it "uploads nothing if the last package's signature is invalid" do
		build
		sign
		mock(publisher) do |wrapper|
			wrapper.wrap(:system) do |original, *arguments, **options|
				raise "Invalid signature" if arguments[3] == "verify" && arguments[4].end_with?(files.last)
				original.call(*arguments, **options)
			end
		end
		
		expect{publisher.publish(42)}.to raise_exception(RuntimeError, message: be =~ /Invalid signature/)
		expect(publisher.uploads).to be == []
	end
	
	it "uploads nothing if any package changes after it was recorded" do
		files.each do |file|
			build
			sign
			File.binwrite(File.join(pkg, file), "Changed")
			
			expect{publisher.publish(42)}.to raise_exception(RuntimeError, message: be =~ /digest mismatch/)
		end
		expect(publisher.uploads).to be == []
	end
	
	it "rejects a receipt which does not describe every configured package" do
		receipt = build
		sign
		ruby = receipt.fetch(:packages).last
		incomplete = receipt.reject{|key, _| key == :packages}
		
		[receipt.merge(packages: [ruby]), receipt.merge(packages: receipt.fetch(:packages).reverse), incomplete.merge(ruby.slice(:file, :sha256))].each do |changed|
			File.write(File.join(pkg, "release.json"), JSON.generate(changed))
			
			expect{publisher.publish(42)}.to raise_exception(RuntimeError, message: be =~ /different packages/)
		end
		expect(publisher.uploads).to be == []
	end
	
	with "an unsuitable platform build" do
		it "requires the platform package" do
			publisher.artifacts = []
			expect{build}.to raise_exception(RuntimeError, message: be =~ /no java package/)
			
			publisher.artifacts = [{"name" => "package-java", "expired" => true}]
			expect{build}.to raise_exception(RuntimeError, message: be =~ /no java package/)
		end
		
		it "rejects unexpected filenames" do
			bytes = File.binread(java_package)
			[{}, {"example-1.0.2-java.gem" => bytes}, {files.first => bytes, "release.json" => "{}"}, {files.last => bytes}].each do |contents|
				provide(contents)
				
				expect{build}.to raise_exception(RuntimeError, message: be =~ /must provide only example-1.0.1-java.gem/)
			end
			expect(File).not.to be(:exist?, File.join(pkg, "release.json"))
		end
		
		it "rejects unexpected contents before recording them" do
			package = build_package("changed", platform_source.merge("lib/example.rb" => "Malicious"), platform: "java")
			provide({files.first => File.binread(package)})
			
			expect{build}.to raise_exception(RuntimeError, message: be =~ /different contents/)
			expect(File).not.to be(:exist?, File.join(pkg, "release.json"))
		end
		
		it "cannot publish by impersonating the retained release" do
			provide({files.first => "", "release.json" => "{}"}, name: artifact)
			
			expect{build}.to raise_exception(KeyError)
			expect(publisher.uploads).to be == []
		end
	end
end
