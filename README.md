[![Tests](https://github.com/danwoolley/reso_transport/actions/workflows/test.yml/badge.svg)](https://github.com/danwoolley/reso_transport/actions/workflows/test.yml)

# ResoTransport

A Ruby gem for connecting to and interacting with RESO WebAPI services.  Learn more about what that is by checking out the [RESO WebAPI](https://www.reso.org/reso-web-api/) Documentation.

## Installation

Add this line to your application's Gemfile:

```ruby
gem 'reso_transport', git: 'https://github.com/danwoolley/reso_transport'
```

And then execute:

    $ bundle

This is a fork of [wrstudios/reso_transport](https://github.com/wrstudios/reso_transport). The `reso_transport` gem on rubygems.org is the original, not this fork, so install from git as above. To stay on a release, add `tag: 'v2.4.0'` (see the [changelog](CHANGELOG.md)). Ruby 3.1 or newer is required.

## Usage


### Compatability

This gem has been tested to work with:

* [Spark Platform](https://sparkplatform.com)
* [Trestle](https://trestle.corelogic.com)
* [Bridge Interactive](https://www.bridgeinteractive.com)


### Logging

You can either set a global logger in an initializer file:

```ruby
ResoTransport.configure do |c|
  c.logger = Logger.new("some_log_file")
  # OR
  c.logger = Rails.logger
end

```
Or you can set a logger for each specific instance of a client which can be useful for debugging:

```ruby
@client = ResoTransport::Client.new(config.merge(logger: Logger.new("logfile")))
```

Without a logger nothing is logged. The `Authorization` header is never written to the log.


### Getting Connected

There are 2 strategies for authentication.

**Bearer Token**

It's simple to use a static access token if your token never expires:

```ruby
  @client = ResoTransport::Client.new({
    md_file: METADATA_CACHE,
    endpoint: ENDPOINT_URL,
    use_replication_endpoint: false # this is the default and can be ommitted
    authentication: {
      access_token: TOKEN,
      token_type: "Bearer" # this is the default and can be ommitted
    }
  })
```


**Authorization Endpoint**

If the connection requires requesting a new token periodically, it's easy to provide that information:

```ruby
  @client = ResoTransport::Client.new({
    md_file: METADATA_CACHE,
    endpoint: ENDPOINT_URL
    authentication: {
      endpoint: AUTH_ENDPOINT,
      client_id: CLIENT_ID,
      client_secret: CLIENT_SECRET,
      grant_type: "client_credentials", # these are the default and can be ommitted
      scope: "api"
    }
  })
```

This will pre-fetch a token from the provided endpoint when the current token is either non-existent or has expired.

**Keeping the token between processes**

Each new process signs in again by default. To reuse a token until it expires, give the client somewhere to keep it:

```ruby
  @client = ResoTransport::Client.new({
    endpoint: ENDPOINT_URL,
    token_store: "/private/path/#{@mls.name}-token.json",
    authentication: { ... }
  })
```

The file holds a live access token, so it's created readable only by its owner; keep it out of your repo and anywhere shared. If the server rejects a stored token, it's thrown away and a new one is fetched. Instead of a path you can pass any object with `read` (returns a `ResoTransport::Authentication::Access` or `nil`), `write(access)` and `clear`. Use `Access#to_h` and `Access.from_h` to serialize it.

### Connections

Requests reuse one open connection to the server (via `faraday-net_http_persistent`), so only the first request pays for the TCP and TLS handshakes. To use a different Faraday adapter, pass `adapter:`, e.g. `adapter: :net_http`.

The `use_replication_endpoint` flag will append `/replication` to all resource queries if set to `true`. This is required by some data sources to query resources beyond 10,000 records.

When using this feature, you can retrieve the next link by accessing `next_link` after gettings results:
```
  results = @client.resources["Property"].query.results
  next_link = @client.resources["Property"].query.next_link
```

### Retries and Timeouts

When the server answers 429, 502, 503 or 504, the request is sent again, up to 3 times. It waits as long as the server's `Retry-After` header asks, or else 1, 2, then 4 seconds, and never more than 30 seconds at a time. If the retries run out you get the same `ResoTransport::RequestError` as before. Connection failures and timeouts are not retried.

```ruby
  @client = ResoTransport::Client.new({
    endpoint: ENDPOINT_URL,
    authentication: { ... },
    retries: {
      max: 5,                 # tries after the first; default 3
      max_wait: 60,           # longest single wait in seconds; default 30
      statuses: [429, 503],   # default [429, 502, 503, 504]
      on_retry: ->(info) { warn "HTTP #{info[:status]}; retrying in #{info[:wait]}s (#{info[:attempt]} of #{info[:max]})" }
    },
    open_timeout: 10,         # seconds to open a connection; this is the default
    timeout: 60               # seconds to wait for the server to send more; this is the default
  })
```

Pass `retries: false` to turn retrying off, for example if your own code already retries. The timeouts also apply to the token request. Pass `nil` for either timeout to fall back to Ruby's own default, and anything in `faraday_options[:request]` takes precedence.

### Caching Metadata

The metadata file itself is large and parsing it is slow, so ResoTransport has built in support for caching the metadata to your file system. In the example above
you would replace `METADATA_CACHE` with a path to a file to store the metadata.

```
  md_file: "reso_md_cache/#{@mls.name}",
```

This will store the metadata to a file with `@mls.name` in a folder named `reso_md_cache` in the relative root of your app.

**Customize your cache**

If you don't have access to the file system, like on Heroku, or you just don't want to store the metadata on the file system, you can provide your down metadata cache class.

```ruby
class MyCacheStore < ResoTransport::MetadataCache

  def read
    # read `name` from somewhere
  end

  def write(data)
    # write `name` with `data` somewhere
    # return an IO instance
  end

end
```

The metadata parser expects to recieve an IO instance so just make sure your `read` and `write` methods return one.

And you can instruct the client to use that cache store like so:

```
  md_file: "reso_md_cache/#{@mls.name}",
  md_cache: MyCacheStore
```


**Skip cache altogether**

Caching the metadata is not actually required, just be aware that it will be much slower. To skip caching just omit the related keys
when instantiating a new Client.

```ruby
  @client = ResoTransport::Client.new({
    endpoint: ENDPOINT_URL
    authentication: {
      endpoint: AUTH_ENDPOINT,
      client_id: CLIENT_ID,
      client_secret: CLIENT_SECRET,
    }
  })
```


### Resources

Once you have a successful connection you can explore what resources are available from the API:


```ruby
  @client.resources
  #=> {"Property"=>#<ResoTransport::Resource entity_set="Property", schema="ODataService">, "Office"=>#<ResoTransport::Resource entity_set="Office", schema="ODataService">, "Member"=>#<ResoTransport::Resource entity_set="Member", schema="ODataService">}

  @client.resources["Property"]
  #=> #<ResoTransport::Resource entity_set="Property", schema="ODataService">

  @client.resources["Property"].query.limit(1).results
  #=> Results Array
```

If the resource contains localizations you can access those as well.

```ruby
@client.resources["Property"].localizations
#=> {"CommercialSale"=>{"Name"=>"CommercialSale", "ResourcePath"=>"/Property?Class=CommercialSale", "Description"=>"Contains data for Commercial searches.", "DateTimeStamp"=>"2021-05-03T18:13:20.643-07:00"}, "Residential"=>{"Name"=>"Residential", "ResourcePath"=>"/Property?Class=Residential", "Description"=>"Contains data for Residential searches.", "DateTimeStamp"=>"2021-05-03T18:13:20.643-07:00"}}
```

If a resource contains localizations you must select one by name, before querying, like so:

```ruby
@client.resources["Property"].localization('Residential').query.limit(1).results
```

#### Querying

ResoTransport provides powerful querying capabilities:

To get 10 listings in Los Angeles between 900K and 1M and at least 5 bedrooms:
```ruby
  @resource.query.
    eq(City: "Los Angeles").
    le(ListPrice: 1_000_000).
    ge(ListPrice: 900_000, Bedrooms: 5).
    limit(10).
    results
```

To get 10 listings in Los Angeles OR Hollywood between 900K and 1M and at least 5 bedrooms:
```ruby
  @resource.query.
  any {
    eq(City: "Los Angeles").eq(City: "Hollywood")
  }.
  le(ListPrice: 1_000_000).
  ge(ListPrice: 900_000, Bedrooms: 5).
  limit(10).
  results
```

#### One Record by Key

```ruby
  listing = @resource.find("20240305123456", select: %w[ListingKey ListPrice], expand: "Media")
```

Returns the record, parsed like query results, or `nil` if there's no such record. The key is quoted or not according to the key field's type.

#### Paging

`results` returns one page. To walk every page, following the server's next links:

```ruby
  @resource.query.eq(City: "Brea").limit(200).each_page do |records|
    save(records)
  end

  @resource.query.each_record.first(500)   # stops fetching once it has 500
  query.next_page                          # the page after the last one fetched, or nil
```

Without a block, `each_page` and `each_record` return Enumerators, so only the pages you use are requested.

#### Default Filters

To add a filter to every query a client sends, for example to narrow a shared feed to one source:

```ruby
  @client = ResoTransport::Client.new({
    endpoint: ENDPOINT_URL,
    authentication: { ... },
    default_filters: ["OriginatingSystemName eq 'CRMLS'"]
  })
```

Each is a raw OData expression, ANDed onto the query's own filter (an expression with a top-level `or` is parenthesized first). They apply to `results`, `count`, paging and `find`. For filters that depend on the resource, pass something callable: `default_filters: ->(resource) { resource.property("City") ? ["City ne null"] : [] }`.

#### Checking the Connection

```ruby
  response = @client.ping    # one authenticated request to the service root
  response.success?
```

`ping` returns the response whatever its status. It raises `ResoTransport::AccessDenied` if the credentials are rejected and `ResoTransport::NoResponse` if the server can't be reached.

#### Expanding Child Records

To see what child records can be expanded look at `expandable`:

```ruby
  @resource.expandable
  #=> [#<struct ResoTransport::Property name="Media", data_type="Collection(RESO.Media)", attrs={"Name"=>"Media", "Type"=>"Collection(RESO.Media)"}, multi=true, enum=nil, complex_type=nil, entity_type=#<struct ResoTransport::EntityType name="Media", base_type=nil, primary_key="MediaKey", schema="CoreLogic.DataStandard.RESO.DD">> ...]
```

Use `expand` to expand child records with the top level results.

```ruby
  @resource.query.expand("Media").limit(10).results
  #=> Results Array
```

You have several options to expand multiple child record sets. Each of these will have the same result.

```ruby
  @resource.query.expand("Media", "Office").limit(10).results

  @resource.query.expand(["Media", "Office"]).limit(10).results

  @resource.query.expand("Media").expand("Office").limit(10).results
```

### Results Array

The results are parsed according to the metadata with some things worth mentioning:

* Date fields are parsed into ruby `DateTime` objects
* Enumeration fields are parsed into either the `Name` or `Annotation -> String` of the member that is represented.
* Collections or Enumerations with `is_flags=true` will also be parsed into an `Array`.

### Enumerations

Enumerations are essentially a mapping of system values and display values.  To see a mapping:

```ruby
  @resource.property("StandardStatus").enum.mapping

  => {
       "Active"=>"Active",
       "ActiveUnderContract"=>"Active Under Contract",
       "Canceled"=>"Canceled",
       "Closed"=>"Closed",
       "ComingSoon"=>"Coming Soon",
       "Delete"=>"Delete",
       "Expired"=>"Expired",
       "Hold"=>"Hold",
       "Incomplete"=>"Incomplete",
       "Pending"=>"Pending",
       "Withdrawn"=>"Withdrawn"
     }
```

Most Enumerations will ultimately be used to fill a dropdown with options to select from.  Like so:

```ruby
  @resource.property("StandardStatus").enum.mapping.values
  #=> ["Active", "Active Under Contract", "Canceled", "Closed", "Coming Soon", "Delete", "Expired", "Hold", "Incomplete", "Pending", "Withdrawn"]
```

When querying for an enumeration value, you can provide either the system name, or the display name and it will be converted to the correct value. This allows your programs to not worry too much about the system values.

```ruby
  @resource.query.eq(StandardStatus: "Active Under Contract").limit(1).compile_params
  #=> {"$top"=>1, "$filter"=>"StandardStatus eq 'ActiveUnderContract'"}
```

### Troubleshooting

In the event there are connection issues, the following errors are raised:

* `ResoTransport::NoResponse` - The server did not respond to the request
* `ResoTransport::RequestError` - The server responded with a status code outside the 200 range
* `ResoTransport::ResponseError` - The server responded with errors in the body
* `ResoTransport::AccessDenied` - Check your authentication details
* `ResoTransport::LocalizationRequired` - Provide one of the required localizations through the `localization` method
* `ResoTransport::EncodeError` - No match was found for one or more of the properties

The Faraday Request hash is attached to the error for `NoResponse`, `RequestError`, `ResponseError`, and `AccessDenied`.  A Faraday Response is attached on `RequestError`, `ResponseError`, and `AccessDenied`.

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake test` to run the tests, and `rake rubocop` to check the code style (`rake` runs both; CI runs both too). The integration tests talk to real MLS servers: copy `sample_secrets.yml` to `secrets.yml` and fill in your credentials to run them. Without that file they're skipped, and only the tests that need no credentials run; that's what CI runs. Those cover the metadata parser, value parsing and encoding, query building and the client, using `test/fixtures/metadata.xml` and Faraday's test adapter (see `OfflineClient` in `test/test_helper.rb`). You can also run `bin/console` for an interactive prompt that will allow you to experiment.

To install this gem onto your local machine, run `bundle exec rake install`. To release a new version, update the version number in `version.rb`, and then run `bundle exec rake release`, which will create a git tag for the version, push git commits and tags, and push the `.gem` file to [rubygems.org](https://rubygems.org).


## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/[USERNAME]/reso_transport. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [Contributor Covenant](http://contributor-covenant.org) code of conduct.

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).

## Code of Conduct

Everyone interacting in the ResoTransport project’s codebases, issue trackers, chat rooms and mailing lists is expected to follow the [code of conduct](https://github.com/[USERNAME]/reso_transport/blob/master/CODE_OF_CONDUCT.md).
